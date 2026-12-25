#' Requests
#'
#' A [route()] handler that names a `req` argument receives the request.
#' doorbell copies a part of the request into R when you ask for it.
#'
#' * `req$method()`: the HTTP method, such as `"GET"`
#' * `req$path()`: the path, still percent-encoded
#' * `req$query()`: the query string with its `?`, or `""`
#' * `req$query_params()`: the decoded query string, as a named list. A repeated
#'   key gives a longer vector.
#' * `req$header(name)`: one header, or `NULL`. Case doesn't matter.
#' * `req$headers()`: every header, as a named character vector
#' * `req$cookies()`: the cookies, as a named list
#' * `req$body()`: the body, as a raw vector
#' * `req$body_length()`: the size of the body in bytes
#' * `req$elapsed()`: seconds since the request arrived
#' * `req$remote_addr()`, `req$remote_port()`: the client's address
#'
#' @name request
#' @examples
#' router() |>
#'   route_get("/", \(req) paste("Hello,", req$header("user-agent")))
NULL

#' Decode a request body
#'
#' doorbell calls `read_body()` when a [route()] handler names a `body`
#' argument.
#'
#' @param req A [request].
#' @return The `Content-Type` decides the result:
#' * JSON: the R object from [yyjsonr::read_json_raw()]
#' * a form: a named list. A text field is a string, and a repeated field is a
#'   longer vector. A file is a list of `name`, `type` and `content`, a raw
#'   vector. A field with several files is a list of those.
#' * text: a string
#' * anything else: a raw vector
#'
#' An empty body gives `NULL`. A body that doesn't match its `Content-Type` stops
#' the request with status 400, and so does JSON with more than 500 levels.
#' @examples
#' router() |>
#'   route_post("/sum", \(body) list(total = sum(body$values))) |>
#'   route_post("/photo", \(body) {
#'     paste(body$photo$name, "has", length(body$photo$content), "bytes")
#'   })
#' @export
read_body <- function(req) {
  if (!inherits(req, "HttpRequest")) {
    stop_input_type(req, "a request")
  }
  bytes <- req$body()
  if (length(bytes) == 0) {
    return(NULL)
  }
  content_type <- req$header("content-type") %||% ""
  type <- tolower(trimws(sub(";.*", "", content_type)))
  if (grepl("^application/(.+\\+)?json$", type)) {
    if (nests_deeper(bytes, 500L)) {
      abort_request(400L, "The body nests too deeply\n")
    }
    tryCatch(
      yyjsonr::read_json_raw(bytes),
      error = \(e) abort_request(400L, "The body is not valid JSON\n")
    )
  } else if (type == "application/x-www-form-urlencoded") {
    tryCatch(
      parse_form_body(bytes),
      error = \(e) abort_request(400L, "The body is not a valid form\n")
    )
  } else if (type == "multipart/form-data") {
    parts <- tryCatch(
      parse_multipart(bytes, content_type),
      error = \(e) abort_request(400L, "The body is not a valid form\n")
    )
    collect_parts(parts)
  } else if (startsWith(type, "text/")) {
    decode_text(bytes)
  } else {
    bytes
  }
}

decode_text <- function(bytes) {
  text <- if (any(bytes == 0)) NA else rawToChar(bytes)
  if (is.na(text) || !validUTF8(text)) {
    abort_request(400L, "The body is not UTF-8 text\n")
  }
  Encoding(text) <- "UTF-8"
  text
}

# Group the parts of a form by field.
collect_parts <- function(parts) {
  values <- lapply(parts, function(part) {
    if (is.null(part$filename)) {
      return(decode_text(part$content))
    }
    list(
      name = part$filename,
      type = part$media_type %||% "application/octet-stream",
      content = part$content
    )
  })
  fields <- vapply(parts, `[[`, "", "field")
  groups <- split(values, factor(fields, unique(fields)))
  lapply(groups, function(group) {
    if (all(vapply(group, is.character, NA))) {
      unlist(group)
    } else if (length(group) == 1) {
      group[[1]]
    } else {
      group
    }
  })
}
