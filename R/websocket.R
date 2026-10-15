#' WebSocket connection
#'
#' A server-side WebSocket connection, passed to an app's `onWSOpen`
#' function. Compatible with httpuv's `WebSocket` class.
#'
#' @export
WebSocket <- R6Class(
  "WebSocket",
  public = list(
    #' @description Create a WebSocket. Not called directly; see
    #'   [startServer()].
    #' @param handle The connection handle.
    #' @param req The Rook request environment that opened the connection.
    initialize = function(handle, req) {
      self$handle <- handle
      self$request <- req
    },
    #' @description Register a callback run for every received message,
    #'   called as `func(binary, message)`.
    #' @param func A function.
    onMessage = function(func) {
      self$messageCallbacks <- c(self$messageCallbacks, func)
    },
    #' @description Register a callback run when the connection closes.
    #' @param func A function with no arguments.
    onClose = function(func) {
      self$closeCallbacks <- c(self$closeCallbacks, func)
    },
    #' @description Send a message.
    #' @param message A raw vector (binary) or a string (text).
    send = function(message) {
      if (is.null(self$handle)) {
        return(invisible())
      }
      if (is.raw(message)) {
        self$handle$send_binary(message)
      } else {
        self$handle$send_text(enc2utf8(as.character(message)))
      }
      invisible()
    },
    #' @description Close the connection.
    #' @param code A WebSocket close code.
    #' @param reason A short explanation.
    close = function(code = 1000L, reason = "") {
      if (is.null(self$handle)) {
        return(invisible())
      }
      code <- as.integer(code)
      if (is.na(code) || code < 0 || code > 65535) {
        warning("Invalid websocket error code: ", code)
        code <- 1001L
      }
      self$handle$close(code, enc2utf8(as.character(reason)))
      self$handle <- NULL
      invisible()
    },
    #' @field handle The connection handle, or `NULL` once closed.
    handle = NULL,
    #' @field messageCallbacks Functions run on each message.
    messageCallbacks = list(),
    #' @field closeCallbacks Functions run when the connection closes.
    closeCallbacks = list(),
    #' @field request The Rook request environment that opened the connection.
    request = NULL
  )
)
