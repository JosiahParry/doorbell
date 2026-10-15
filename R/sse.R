#' Server-sent events
#'
#' Return `sse(setup)` from a handler to answer with an event stream.
#' `setup(stream)` runs once the response headers are sent, and sends events
#' with `stream$send(data, event = NULL, id = NULL, retry = NULL)` whenever
#' it likes. Sending never blocks: schedule work with [later::later()],
#' promises, or `coro::async()` functions, which all run on R's event loop.
#'
#' The stream stays open until `stream$close()` is called, the client
#' disconnects, or, if `setup` returns a promise (as `coro::async()`
#' functions do), that promise settles. Functions registered with
#' `stream$on_close()` run in every case. Rust sends keep-alive comments
#' while the stream is idle.
#'
#' A reconnecting client sends the id of the last event it saw, available
#' as `req$header("last-event-id")`.
#'
#' @param setup A function of one argument, the stream.
#' @return An object to return from a handler.
#' @seealso [sse_channel()] to send the same events to many clients.
#' @examples
#' app <- router() |>
#'   route("GET", "/ticks", function(req) {
#'     sse(function(stream) {
#'       n <- 0
#'       tick <- function() {
#'         if (!stream$is_open()) return()
#'         n <<- n + 1
#'         stream$send(n, event = "tick", id = n)
#'         later::later(tick, 1)
#'       }
#'       tick()
#'     })
#'   })
#' @export
sse <- function(setup) {
  if (!is.function(setup)) {
    stop("`setup` must be a function.", call. = FALSE)
  }
  structure(list(setup = setup), class = "httprs_sse")
}

#' Broadcast event streams
#'
#' A channel that any number of clients subscribe to. Route to it with
#' [route()]: subscribing happens in Rust and never involves R. Calling
#' `channel$publish(data, event = NULL, id = NULL)` formats the event once and
#' Rust sends it to every subscriber, so publishing costs the same for one
#' client or ten thousand. `channel$subscribers()` counts connected clients.
#'
#' A client that falls more than `capacity` events behind skips ahead and is
#' sent a comment saying how many it missed.
#'
#' @param capacity How many events a slow client may fall behind.
#' @examples
#' news <- sse_channel()
#' app <- router() |> route("GET", "/news", news)
#' # later, from anywhere in the session:
#' news$publish("{\"headline\": \"hello\"}", event = "news")
#' @export
sse_channel <- function(capacity = 256L) {
  SseChannel$new(as.integer(capacity))
}

start_sse <- function(req, setup) {
  stream <- req$start_sse()
  if (!stream$is_open()) {
    return(invisible())
  }
  assign(stream$id(), stream, envir = .httprs$sse)
  result <- tryCatch(setup(stream), error = function(e) {
    message("httprs: error in sse() setup: ", conditionMessage(e))
    stream$close()
    NULL
  })
  if (is.object(result) && promises::is.promising(result)) {
    promises::finally(
      promises::catch(result, function(e) {
        message("httprs: error in sse() stream: ", conditionMessage(e))
      }),
      function() stream$close()
    )
  }
  invisible()
}

# Run a closed stream's on_close callbacks and forget it.
close_sse <- function(id) {
  stream <- .httprs$sse[[id]]
  if (is.null(stream)) {
    return(invisible())
  }
  rm(list = id, envir = .httprs$sse)
  for (callback in stream$close_callbacks()) {
    try(callback())
  }
  invisible()
}
