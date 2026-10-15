#' Streamed responses
#'
#' Return `stream_response(setup)` from a handler to send the body in chunks
#' as R produces them, for example Arrow IPC record batches, newline-delimited
#' JSON, or a large export. The status and headers go out at once; then
#' `setup(stream)` runs and writes chunks with `stream$write(data)`, where
#' `data` is a raw vector, or a character vector sent as UTF-8 text.
#'
#' Writing never blocks: each chunk is handed to Rust and sent as soon as the
#' client can take it. Write everything in `setup`, or schedule more writes
#' with [later::later()], promises or `coro::async()` functions.
#' `stream$buffered()` reports bytes written but not yet sent, so a producer
#' can wait for a slow client before writing more.
#'
#' The response ends when `stream$close()` is called, the client
#' disconnects, or, if `setup` returns a promise, that promise settles.
#' Remember to close the stream: until then the client keeps waiting for
#' more. `stream$is_open()` is `FALSE` once the client has gone, and
#' functions registered with `stream$on_close()` run in every case.
#'
#' Streamed responses are never compressed or cached, and are sent with
#' chunked transfer encoding.
#'
#' `stream_upgrade()` does the same from inside a framework running on
#' doorbell, like [sse_upgrade()].
#'
#' @param setup A function of one argument, the stream.
#' @param type The `Content-Type` of the response.
#' @param status The HTTP status code.
#' @param headers A named list or character vector of extra response
#'   headers.
#' @param request The framework's request object.
#' @return `stream_response()` returns an object to return from a handler.
#'   `stream_upgrade()` returns `TRUE`, invisibly.
#' @seealso [sse()] for server-sent events.
#' @examples
#' app <- router() |>
#'   route("GET", "/numbers", function(req) {
#'     stream_response(function(stream) {
#'       for (i in 1:10) stream$write(paste0(i, "\n"))
#'       stream$close()
#'     }, type = "text/plain")
#'   })
#'
#' # An Arrow IPC stream, sent 64 KB at a time.
#' if (requireNamespace("nanoarrow", quietly = TRUE)) {
#'   app <- router() |>
#'     route("GET", "/cars", function(req) {
#'       con <- rawConnection(raw(), "wb")
#'       nanoarrow::write_nanoarrow(datasets::mtcars, con)
#'       ipc <- rawConnectionValue(con)
#'       close(con)
#'       stream_response(function(stream) {
#'         for (i in seq(1, length(ipc), by = 65536)) {
#'           stream$write(ipc[i:min(i + 65535, length(ipc))])
#'         }
#'         stream$close()
#'       }, type = "application/vnd.apache.arrow.stream")
#'     })
#' }
#' @export
stream_response <- function(
  setup,
  type = "application/octet-stream",
  status = 200L,
  headers = list()
) {
  if (!is.function(setup)) {
    stop("`setup` must be a function.", call. = FALSE)
  }
  headers <- as.list(headers)
  headers[["Content-Type"]] <- type
  structure(
    list(setup = setup, response = list(status = status, headers = headers)),
    class = "doorbell_stream"
  )
}

#' @rdname stream_response
#' @export
stream_upgrade <- function(
  request,
  setup,
  type = "application/octet-stream",
  status = 200L,
  headers = list()
) {
  req <- doorbell_request(request)
  if (is.null(req)) {
    stop(
      "Streamed responses need the app to run on doorbell. ",
      "Call mask_fiery() or mask_plumber2() before starting it.",
      call. = FALSE
    )
  }
  resp <- stream_response(
    setup,
    type = type,
    status = status,
    headers = headers
  )
  start_stream(req, resp)
  invisible(TRUE)
}

start_stream <- function(req, resp) {
  run_stream(req$start_stream(resp$response), resp$setup, "stream_response()")
}

# Track an open stream and run its setup. A promise returned by setup closes
# the stream when it settles.
run_stream <- function(stream, setup, what) {
  if (!stream$is_open()) {
    return(invisible())
  }
  assign(stream$id(), stream, envir = .doorbell$streams)
  result <- tryCatch(setup(stream), error = function(e) {
    message("doorbell: error in ", what, " setup: ", conditionMessage(e))
    stream$close()
    NULL
  })
  if (is.object(result) && promises::is.promising(result)) {
    promises::finally(
      promises::catch(result, function(e) {
        message("doorbell: error in ", what, " stream: ", conditionMessage(e))
      }),
      function() stream$close()
    )
  }
  invisible()
}

# Run a closed stream's on_close callbacks and forget it.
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
