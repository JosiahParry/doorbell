#' Requests
#'
#' A [route()] handler or layer that names a `req` argument receives the
#' request. doorbell reads a part of it when you ask for it.
#'
#' * `req$params`: the path parameters, as a named list of strings
#' * `req$query`: the decoded query string, as a named list. A repeated key gives
#'   a longer vector.
#' * `req$body`: the decoded body. See below.
#' * `req$session`: what [set_session()] stored about the visitor, as a named
#'   list. It needs [add_sessions()].
#' * `req$method()`: the HTTP method, such as `"GET"`
#' * `req$path()`: the path, still percent-encoded
#' * `req$header(name)`: one header, or `NULL`. Case doesn't matter.
#' * `req$headers()`: every header, as a named character vector
#' * `req$cookies()`: the cookies, as a named list
#' * `req$query_string()`: the query string with its `?`, or `""`
#' * `req$body_raw()`: the body, as a raw vector
#' * `req$body_length()`: the size of the body in bytes
#' * `req$elapsed()`: seconds since the request arrived
#' * `req$remote_addr()`, `req$remote_port()`: the client's address
#'
#' @section The body:
#' The `Content-Type` decides what `req$body` is:
#' * JSON: the R object from [yyjsonr::read_json_raw()]
#' * a form: a named list. A text field is a string, and a repeated field is a
#'   longer vector. A file is a list of `name`, `type` and `content`, a raw
#'   vector. A field with several files is a list of those.
#' * text: a string
#' * a type from [register_content_type()]: what your function returns
#' * anything else: a raw vector
#'
#' An empty body gives `NULL`. A body that doesn't match its `Content-Type` stops
#' the request with status 400, and so does JSON with more than 500 levels.
#'
#' @name request
#' @examples
#' router() |>
#'   route_get("/", \(req) paste("Hello,", req$header("user-agent"))) |>
#'   route_get("/users/{id}", \(req) paste("User", req$params$id)) |>
#'   route_get("/search", \(req) paste("Results for", req$query$q)) |>
#'   route_post("/sum", \(req) list(total = sum(req$body$values))) |>
#'   route_post("/photo", \(req) {
#'     photo <- req$body$photo
#'     paste(photo$name, "has", length(photo$content), "bytes")
#'   })
NULL

# An environment, so that the parts it has read stay read. Names that start with
# a dot are doorbell's own.
#
# `page` is the request of a live page that connects again. `ptr` then has the
# new headers and cookies, and `page` the path and query string.
new_request <- function(ptr, params, route, page = NULL) {
  req <- new.env(parent = emptyenv())
  req$params <- params
  req$.ptr <- ptr
  req$.route <- route
  if (!is.null(page)) {
    req$.page <- page
  }
  class(req) <- "doorbell_request"
  req
}

get_pointer <- function(req) .subset2(req, ".ptr")

request_methods <- c(
  "method",
  "path",
  "header",
  "headers",
  "cookies",
  "body_length",
  "elapsed",
  "remote_addr",
  "remote_port"
)

#' @export
`$.doorbell_request` <- function(x, name) {
  value <- .subset2(x, name)
  if (!is.null(value) || exists(name, envir = x, inherits = FALSE)) {
    return(value)
  }
  page <- .subset2(x, ".page")
  if (!is.null(page) && name %in% c("path", "query", "query_string")) {
    return(`$.doorbell_request`(page, name))
  }
  ptr <- .subset2(x, ".ptr")
  if (name %in% request_methods) {
    return(`$.HttpRequest`(ptr, name))
  }
  route <- .subset2(x, ".route")
  value <- switch(
    name,
    query_string = return(`$.HttpRequest`(ptr, "query")),
    body_raw = return(`$.HttpRequest`(ptr, "body")),
    query = ptr$query_params(),
    body = decode_body(
      ptr$body(),
      ptr$header("content-type") %||% "",
      route$types
    ),
    session = read_session(ptr, route),
    cli::cli_abort(
      c(
        "A request has no {.code {name}}.",
        i = "See {.help doorbell::request} for what it has."
      ),
      call = NULL
    )
  )
  assign(name, value, envir = x)
  value
}

#' @export
`[[.doorbell_request` <- `$.doorbell_request`

#' @export
print.doorbell_request <- function(x, ...) {
  cat("<request> ", x$method(), " ", x$path(), x$query_string(), "\n", sep = "")
  invisible(x)
}

read_session <- function(ptr, route) {
  if (is.null(route$sessions)) {
    cli::cli_abort(
      "Call {.fn add_sessions} on the router to use {.code req$session}.",
      call = NULL
    )
  }
  if (route$is_cached) {
    cli::cli_abort(
      c(
        "The cached route {.val {route$path}} can't use {.code req$session}.",
        i = "The cache sends one response to every visitor."
      ),
      call = NULL
    )
  }
  open_session(ptr, route$sessions)
}

#' Decode a request body
#'
#' `read_body(req)` is the same as `req$body`.
#'
#' @param req A [request].
#' @return The decoded body, which [request] describes.
#' @examples
#' router() |>
#'   route_post("/sum", \(req) list(total = sum(read_body(req)$values)))
#' @export
read_body <- function(req) {
  if (!inherits(req, "doorbell_request")) {
    stop_input_type(req, "a request")
  }
  req$body
}
