#' Read server-sent events
#'
#' Use `read_events()` to subscribe to an event stream, and call `on_event` for each
#' event. R isn't blocked.
#'
#' The argument of `on_event` is a list:
#'
#' * `type`: the event's name, or `"message"` if it has none.
#' * `data`: an R object for a JSON array or object, and otherwise text.
#' * `id`: the event's id, or `NULL`.
#'
#' You get events in order, one at a time. Return a promise from `on_event`, as from
#' a `coro::async()` function, to get the next event after it is done. An error is
#' printed as a message, and you still get the next event.
#'
#' After a lost connection, doorbell connects again in 1 second, or in the `retry`
#' time from the server. The last `id` is sent in the `Last-Event-ID` header, so that
#' you can get the events you missed. The wait between failed attempts is longer each
#' time, up to 10 seconds. After a status such as 204, 401 or 404, you get a message
#' and the subscription is over.
#'
#' While R is busy, up to 2 MB of events are kept in memory, and the rest on the
#' server. There is no limit for events from an [event_channel()].
#'
#' @param source String or [event_channel()]. The URL of an event stream, which can
#'   be in the same R process. An event channel needs no URL and no server.
#' @param on_event Function of an event.
#' @param headers Named list. Request headers for a URL, such as an API key. Use
#'   `Last-Event-ID` to continue where you stopped.
#' @param around Function of `run`, for packages that build on doorbell. It is called
#'   when there are new events. Call `run()` in it to call `on_event` for each of
#'   them. Use it to do something once for many events, such as drawing a page.
#' @return A list with a function, `close()`, to end the subscription.
#' @seealso [stream_events()] and [event_channel()] to send events.
#' @examples
#' news <- event_channel()
#' reader <- read_events(news, \(event) print(event$data))
#' news$publish(list(headline = "The kettle is on"))
#' # R does this by itself when the console is idle.
#' service(100)
#' reader$close()
#'
#' \dontrun{
#' read_events(
#'   "https://api.example.com/orders",
#'   \(event) cat(event$type, event$data$item, "\n"),
#'   headers = list(Authorization = paste("Bearer", Sys.getenv("API_KEY")))
#' )
#' }
#' @export
read_events <- function(source, on_event, headers = list(), around = NULL) {
  check_function(on_event)
  check_function(around, allow_null = TRUE)
  ptr <- if (inherits(source, "SseChannel")) {
    source$read()
  } else {
    check_string(source)
    headers <- as.list(headers)
    if (length(headers) > 0 && !is_named(headers)) {
      cli::cli_abort("{.arg headers} must have names.")
    }
    values <- enc2utf8(vapply(headers, as.character, ""))
    tryCatch(
      EventReader$new(source, names2(headers), unname(values)),
      error = \(e) cli::cli_abort("{conditionMessage(e)}.")
    )
  }
  id <- ptr$id()
  reader <- list(ptr = ptr, on_event = on_event, around = around, id = id)
  assign(id, reader, envir = .doorbell$readers)
  arm_doorbell()
  list(
    close = function() {
      ptr$close()
      if (env_has(.doorbell$readers, id)) {
        rm(list = id, envir = .doorbell$readers)
      }
      invisible()
    }
  )
}

# Call `on_event` for each event of a batch after the first `i`.
read_batch <- function(reader, batch, i) {
  on_event <- reader$on_event
  promise <- NULL
  is_done <- FALSE
  # Also after someone interrupted R.
  on.exit(
    if (!is.null(promise)) {
      promise |>
        promises::catch(report) |>
        promises::then(\(...) read_batch(reader, batch, i))
    } else if (is_done) {
      reader$ptr$finish_batch()
    } else {
      later::later(\() read_batch(reader, batch, i))
    }
  )
  report <- function(e) {
    message("doorbell: error in read_events(): ", conditionMessage(e))
  }
  # This takes the events from 'Rust'.
  suspendInterrupts(force(batch))
  n <- length(batch$data)
  run <- function() {
    while (i < n && is.null(promise)) {
      tryCatch(
        while (i < n) {
          i <<- i + 1L
          # `on_event` may have closed the reader.
          if (is.null(.doorbell$readers[[reader$id]])) {
            i <<- n
            break
          }
          data <- batch$data[[i]]
          if (batch$is_json[[i]]) {
            data <- yyjsonr::read_json_str(data)
          }
          id <- batch$id[[i]]
          event <- list(
            type = batch$name[[i]],
            data = data,
            id = if (!is.na(id)) id
          )
          result <- on_event(event)
          if (is.object(result) && promises::is.promising(result)) {
            promise <<- promises::as.promise(result)
            break
          }
        },
        error = report
      )
    }
  }
  if (!is.null(reader$around)) {
    tryCatch(reader$around(run), error = report)
  }
  # After `around`, this usually has nothing left to do.
  run()
  is_done <- TRUE
  invisible()
}
