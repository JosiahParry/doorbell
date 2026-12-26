#' WebSocket connections
#'
#' [route_websocket()] and the `onWSOpen` function of an 'httpuv' app receive a
#' `WebSocket`, which replaces the 'httpuv' class of the same name.
#'
#' @examples
#' router() |>
#'   route_websocket("/echo", function(ws) {
#'     ws$onMessage(function(binary, message) ws$send(message))
#'     ws$onClose(function() message("Client left"))
#'   })
#' @return A `WebSocket` object.
#' @export
WebSocket <- R6Class(
  "WebSocket",
  public = list(
    #' @description Create a WebSocket. doorbell calls this for you.
    #' @param handle The connection handle.
    #' @param req The request that opened the connection.
    initialize = function(handle, req) {
      self$handle <- handle
      self$request <- req
    },
    #' @description Register a function to run for every message.
    #' @param func Function. Receives `binary`, which is `TRUE` for a raw
    #'   vector, and `message`.
    onMessage = function(func) {
      self$messageCallbacks <- c(self$messageCallbacks, func)
    },
    #' @description Register a function to run when the connection closes.
    #' @param func Function without arguments.
    onClose = function(func) {
      self$closeCallbacks <- c(self$closeCallbacks, func)
    },
    #' @description Queue a message and return at once.
    #' @param message A string, or a raw vector for a binary message.
    send = function(message) {
      if (is.null(self$handle)) {
        return(invisible())
      }
      if (is.raw(message)) {
        self$handle$send_binary(message)
      } else {
        self$handle$send_text(enc2utf8(as.character(message)[[1]]))
      }
      invisible()
    },
    #' @description Count the bytes that the client hasn't taken yet.
    buffered = function() {
      if (is.null(self$handle)) 0 else self$handle$buffered()
    },
    #' @description Close the connection.
    #' @param code Integer. A WebSocket close code.
    #' @param reason String. A short explanation for the client.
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
    #' @field handle The connection handle, or `NULL` after you close it.
    handle = NULL,
    #' @field messageCallbacks Functions to run on each message.
    messageCallbacks = list(),
    #' @field closeCallbacks Functions to run when the connection closes.
    closeCallbacks = list(),
    #' @field request The [request], or the Rook environment in an 'httpuv'
    #'   app.
    request = NULL
  )
)

open_websocket <- function(ev) {
  server <- .doorbell$servers[[as.character(ev$server)]]
  if (is.null(server)) {
    ev$handle$close(1001L, "Server stopped")
    return(invisible())
  }
  route <- if (ev$route > 0) server$routes[[ev$route]]
  request <- if (is.null(route)) {
    take_pending(ev$req$id()) %||% rook_env(ev$req)
  } else {
    route$request(ev$req, ev$params)
  }
  ws <- WebSocket$new(ev$handle, request)
  assign(ev$conn, ws, envir = .doorbell$ws)
  tryCatch(
    if (is.null(route)) {
      server$ws_open(ws)
    } else {
      route$open(ws)
    },
    error = function(e) {
      message("doorbell: error in WebSocket handler: ", conditionMessage(e))
      ws$close(1011L, "Error in onWSOpen")
    }
  )
  invisible()
}

receive_message <- function(conn, binary, data) {
  ws <- .doorbell$ws[[conn]]
  if (is.null(ws)) {
    return(invisible())
  }
  tryCatch(
    for (callback in ws$messageCallbacks) {
      callback(binary, data)
    },
    error = function(e) {
      message("Error in onWSMessage: ", conditionMessage(e))
      ws$close(1011L, "Error executing onWSMessage")
    }
  )
  invisible()
}

close_websocket <- function(conn) {
  ws <- .doorbell$ws[[conn]]
  if (is.null(ws)) {
    return(invisible())
  }
  rm(list = conn, envir = .doorbell$ws)
  ws$handle <- NULL
  for (callback in ws$closeCallbacks) {
    try(callback())
  }
  invisible()
}
