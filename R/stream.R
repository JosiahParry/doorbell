#' Stream a response
#'
#' `stream_response()` sends the status and headers, then calls `setup(stream)`
#' to write the body in chunks. Use it for large exports, newline-delimited
#' JSON or Arrow data.
#'
#' * `stream$write(data)` queues a raw or character vector and returns at once.
#'   It returns `FALSE` after the client leaves.
#' * `stream$buffered()` counts the bytes the client hasn't taken yet. Wait for
#'   the client to catch up before you write more.
#' * `stream$is_open()` is `FALSE` after the client leaves or you close.
#' * `stream$on_close(callback)` runs a function after you or the client
#'   close the stream.
#' * `stream$close()` ends the response. The client waits until you call it.
#'
#' `setup` can write everything, or write more later from [later::later()] or a
#' promise. If `setup` returns a promise, as a `coro::async()` function does,
#' doorbell waits for it and then closes the stream.
#'
#' doorbell doesn't compress or cache streams.
#'
#' @param setup Function. Receives the stream.
#' @inheritParams response
#' @return A stream, for a [route()] handler to return.
#' @seealso [stream_events()] for server-sent events, [send_stream()] for other
#'   frameworks.
#' @examples
#' router() |>
#'   route_get("/rows", \() {
#'     stream_response(content_type = "application/x-ndjson", function(stream) {
#'       for (i in 1:1000) {
#'         stream$write(paste0("{\"row\":", i, "}\n"))
#'       }
#'       stream$close()
#'     })
#'   })
#' @export
stream_response <- function(
  setup,
  content_type = "application/octet-stream",
  status = 200L,
  headers = list()
) {
  check_function(setup)
  check_string(content_type)
  structure(
    list(
      setup = setup,
      response = response(
        status = status,
        headers = headers,
        content_type = content_type
      )
    ),
    class = "doorbell_stream"
  )
}

#' Stream server-sent events
#'
#' `stream_events()` sends events to one client. A browser reads them with
#' `new EventSource(url)`.
#'
#' * `stream$send(data, event = NULL, id = NULL, retry = NULL)` queues an event
#'   and returns at once. It returns `FALSE` after the client leaves. Text stays
#'   text, tags become HTML, and other objects become JSON, as in
#'   [as_response()].
#' * `stream$comment(text)` sends a line that clients ignore.
#' * `stream$buffered()`, `stream$is_open()`, `stream$on_close(callback)` and
#'   `stream$close()` do the same as in [stream_response()].
#'
#' doorbell sends a comment every 15 seconds without an event, so proxies keep
#' the connection. A browser that reconnects sends the last `id` it saw as
#' `req$header("last-event-id")`.
#'
#' @inheritParams stream_response
#' @return A stream, for a [route()] handler to return.
#' @seealso [event_channel()] to send the same events to many clients.
#' @examples
#' router() |>
#'   route_get("/clock", \() {
#'     stream_events(function(stream) {
#'       tick <- function() {
#'         if (stream$is_open()) {
#'           stream$send(format(Sys.time()), event = "tick")
#'           later::later(tick, 1)
#'         }
#'       }
#'       tick()
#'     })
#'   })
#' @export
stream_events <- function(setup) {
  check_function(setup)
  structure(
    list(setup = setup, response = response()),
    class = "doorbell_events"
  )
}

#' Broadcast events to many clients
#'
#' Use an event channel as a [route()] handler. 'Rust' subscribes each client
#' and delivers each event, so publishing costs R the same for one client or
#' ten thousand.
#'
#' * `channel$publish(data, event = NULL, id = NULL)` sends an event to every
#'   client and returns how many there are. It converts `data` as
#'   [stream_events()] does.
#' * `channel$subscribers()` counts the clients.
#'
#' @param capacity Integer. How many events a slow client may fall behind.
#'   After that doorbell skips the oldest and tells the client how many it
#'   missed in a comment.
#' @return An event channel.
#' @examples
#' news <- event_channel()
#' app <- router() |> route_get("/news", news)
#' news$publish("The kettle is on", event = "headline")
#' @export
event_channel <- function(capacity = 256L) {
  check_number_whole(capacity, min = 1)
  SseChannel$new(as.integer(capacity))
}

#' Stream from another framework
#'
#' `send_stream()` answers a 'fiery' or 'plumber2' request with a stream.
#' doorbell ignores the response that the framework sends afterward.
#'
#' `handle_events()` turns `function(stream, ...)` into a 'plumber2' handler
#' that streams events. The function can also name any argument a 'plumber2'
#' handler can. In an annotated file, the `@sse` tag does the same:
#'
#' ```
#' #* @get /hello
#' #* @sse
#' function(stream) {
#'   stream$send("hello")
#'   stream$close()
#' }
#' ```
#'
#' @param request The framework's request object.
#' @param stream A [stream_response()] or [stream_events()].
#' @param handler Function. Its first argument receives the stream.
#' @return `send_stream()` returns `TRUE`, invisibly. `handle_events()` returns
#'   a 'plumber2' handler.
#' @seealso [mask_plumber2()]
#' @examplesIf rlang::is_installed("plumber2")
#' library(plumber2)
#'
#' api() |>
#'   api_get("/hello", handle_events(function(stream) {
#'     stream$send("hello")
#'     stream$close()
#'   })) |>
#'   api_get("/rows", function(request) {
#'     rows <- stream_response(function(stream) {
#'       stream$write("1\n2\n")
#'       stream$close()
#'     })
#'     send_stream(request, rows)
#'     Break
#'   })
#' @export
send_stream <- function(request, stream) {
  if (!inherits(stream, c("doorbell_stream", "doorbell_events"))) {
    stop_input_type(stream, "a stream")
  }
  req <- find_request(request)
  if (is.null(req)) {
    cli::cli_abort(c(
      "This app is not running on doorbell.",
      i = "Call {.fn mask_plumber2} or {.fn mask_fiery} before you start it."
    ))
  }
  start_stream(req, stream)
  invisible(TRUE)
}

#' @rdname send_stream
#' @export
handle_events <- function(handler) {
  check_function(handler)
  wanted <- formals(handler)[-1]
  given <- setdiff(names(wanted), "...")
  # 'plumber2' passes only the arguments a handler names, so the new handler
  # names the same ones.
  values <- set_names(lapply(given, as.name), given)
  if ("..." %in% names(wanted)) {
    values <- c(values, list(quote(...)))
  }
  new_function(
    c(
      exprs(request = ),
      wanted[setdiff(given, "request")],
      exprs(... = )
    ),
    expr({
      send_stream(
        !!quote(request),
        stream_events(function(stream) handler(stream, !!!values))
      )
      getExportedValue("plumber2", "Break")
    }),
    env(ns_env("doorbell"), handler = handler)
  )
}

# The doorbell request behind a framework's request object.
find_request <- function(x) {
  if (inherits(x, "doorbell_request")) {
    return(get_pointer(x))
  }
  origin <- tryCatch(x$origin, error = \(e) NULL)
  for (place in list(x, origin)) {
    if (is.environment(place) && env_has(place, "doorbell.request")) {
      return(place$doorbell.request)
    }
  }
  NULL
}

start_stream <- function(req, stream) {
  response <- unclass(stream$response)
  if (inherits(stream, "doorbell_events")) {
    run_stream(req$start_sse(response), stream$setup, "stream_events()")
  } else {
    run_stream(req$start_stream(response), stream$setup, "stream_response()")
  }
}

run_stream <- function(stream, setup, source) {
  if (!stream$is_open()) {
    return(invisible())
  }
  assign(stream$id(), stream, envir = .doorbell$streams)
  result <- tryCatch(setup(stream), error = function(e) {
    message("doorbell: error in ", source, ": ", conditionMessage(e))
    stream$close()
    NULL
  })
  if (is.object(result) && promises::is.promising(result)) {
    promises::as.promise(result) |>
      promises::catch(function(e) {
        message("doorbell: error in ", source, ": ", conditionMessage(e))
      }) |>
      promises::finally(\() stream$close())
  }
  invisible()
}

# The text of an event. 'Rust' raises the condition this returns on failure.
event_text <- function(x) {
  tryCatch(
    {
      if (is.null(x)) {
        return("null")
      }
      response <- as_response(x)
      if (inherits(response, "doorbell_response")) {
        response <- encode_response(response)
      }
      if (!inherits(response, "doorbell_response") || is.list(response$body)) {
        cli::cli_abort("Can't send {.obj_type_friendly {x}} as an event.")
      }
      text <- response$body %||% ""
      if (is.raw(text)) {
        text <- rawToChar(text)
        Encoding(text) <- "UTF-8"
      }
      text
    },
    error = identity
  )
}

close_stream <- function(id) {
  stream <- .doorbell$streams[[id]]
  if (is.null(stream)) {
    return(invisible())
  }
  rm(list = id, envir = .doorbell$streams)
  for (callback in stream$close_callbacks()) {
    try(callback())
  }
  invisible()
}
