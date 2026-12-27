#' Read server-sent events
#'
#' `read_events()` subscribes to an event stream and calls `on_event` for each
#' event. It returns at once, and R stays free for other work.
#'
#' `on_event` receives a list:
#'
#' * `type`: the event's name, or `"message"` if it has none.
#' * `data`: an R object if the server sent a JSON array or object, and
#'   otherwise text.
#' * `id`: the event's id, or `NULL`.
#'
#' Events arrive in order, one at a time. If `on_event` returns a promise, as a
#' `coro::async()` function does, the next event waits for it. After an error,
#' doorbell prints a message and continues with the next event.
#'
#' If the connection ends, doorbell connects again after 1 second, or after the
#' `retry` time from the server. It sends the last `id` in the `Last-Event-ID`
#' header, so that the server can send what you missed. If doorbell can't connect,
#' it waits longer after each attempt, up to 10 seconds. After a status such as
#' 204, 401 or 404, it prints a message and stops.
#'
#' While R is busy, up to 2 MB of events wait in memory, and the rest wait on the
#' server. Events from an [event_channel()] have no limit.
#'
#' @param source String or [event_channel()]. The URL of an event stream, which can
#'   be in the same R process. An event channel needs no URL and no server.
#' @param on_event Function. Receives each event.
#' @param headers Named list. Request headers for a URL, such as an API key. Use
#'   `Last-Event-ID` to continue where you stopped.
#' @param around Function, for packages that build on doorbell. doorbell calls
#'   `around(run)` when events arrive, and `run()` calls `on_event` for each of
#'   them. Use it to do something once for many events, such as drawing a page.
#' @return A list with a function, `close()`, which ends the subscription.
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
