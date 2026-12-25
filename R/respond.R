#' Build a response
#'
#' `respond()` sends text or raw bytes. The others set the body and
#' `Content-Type` for one format:
#'
#' * `respond_json()` converts an R object with [yyjsonr::write_json_raw()]. An
#'   atomic vector becomes an array without its names, so use `as.list()` for an
#'   object.
#' * `respond_html()` takes text or 'htmltools' tags
#' * `respond_file()` sends a file without reading it into R
#' * `redirect()` sends the client to another URL
#'
#' @param body Character or raw vector, or `NULL`. doorbell joins the elements
#'   of a character vector with newlines.
#' @param status Integer. The HTTP status code.
#' @param headers Named list. Response headers.
#' @param type String. The `Content-Type`.
#' @return A response, for a [route()] handler to return.
#' @seealso [set_header()], [set_cookie()], [abort_request()]
#' @examples
#' respond("Created", status = 201L)
#' respond_json(list(id = 1, tags = c("a", "b")))
#' respond_html("<h1>Hello</h1>")
#' redirect("/login")
#' @export
respond <- function(body = NULL, status = 200L, headers = list(), type = NULL) {
  if (!is.null(body) && !is.character(body) && !is.raw(body)) {
    stop_input_type(body, "a character vector, a raw vector or `NULL`")
  }
  # The checks cost more than the rest of the function, so skip the defaults.
  if (!identical(status, 200L)) {
    check_status(status)
  }
  if (length(headers) > 0) {
    headers <- as.list(headers)
    if (!is_named(headers)) {
      cli::cli_abort("{.arg headers} must have names.")
    }
  }
  if (!(is.character(type) && length(type) == 1L && !is.na(type))) {
    check_string(type, allow_null = TRUE)
  }
  if (is.null(type)) {
    type <- default_type(body, headers)
  } else if (length(headers) > 0) {
    headers <- headers[tolower(names(headers)) != "content-type"]
  }
  if (!is.null(type)) {
    headers[["Content-Type"]] <- type
  }
  new_response(body, status, headers)
}

new_response <- function(body, status, headers) {
  x <- list(status = as.integer(status), headers = headers, body = body)
  class(x) <- "doorbell_response"
  x
}

default_type <- function(body, headers) {
  if (
    is.null(body) ||
      length(headers) > 0 && "content-type" %in% tolower(names(headers))
  ) {
    return(NULL)
  }
  if (is.raw(body)) "application/octet-stream" else "text/plain; charset=UTF-8"
}

check_status <- function(status, call = caller_env()) {
  check_number_whole(status, min = 200, max = 599, call = call)
}

#' @rdname respond
#' @param x Object to convert.
#' @param ... Options for [yyjsonr::opts_write_json()]. doorbell writes
#'   length-one vectors as scalars unless you set `auto_unbox = FALSE`.
#' @export
respond_json <- function(x, status = 200L, headers = list(), ...) {
  if (!suits_json(x)) {
    x <- prepare_json(x)
  }
  options <- list2(...)
  options$auto_unbox <- options$auto_unbox %||% TRUE
  json <- yyjsonr::write_json_raw(x, opts = options)
  # yyjsonr includes the C string's final NUL.
  n <- length(json)
  if (n > 0 && json[[n]] == 0) {
    json <- json[seq_len(n - 1L)]
  }
  respond(
    json,
    status = status,
    headers = headers,
    type = "application/json"
  )
}

# yyjsonr needs UTF-8, plain vectors for one-dimensional arrays, and a list for
# a data frame without columns.
prepare_json <- function(x) {
  if (is.data.frame(x) && length(x) == 0) {
    return(list())
  }
  if (!is.null(names(x))) {
    names(x) <- enc2utf8(names(x))
  }
  if (is.factor(x)) {
    levels(x) <- enc2utf8(levels(x))
  }
  if (is.character(x)) {
    x <- enc2utf8(x)
  }
  if (length(dim(x)) == 1) {
    x <- set_names(as.vector(x), names(x))
  }
  if (is.list(x)) {
    attributes <- attributes(x)
    x <- lapply(x, prepare_json)
    attributes(x) <- attributes
  }
  x
}

#' @rdname respond
#' @export
respond_html <- function(x, status = 200L, headers = list()) {
  respond(
    paste(as.character(x), collapse = "\n"),
    status = status,
    headers = headers,
    type = "text/html; charset=UTF-8"
  )
}

#' @rdname respond
#' @param path String. The file to send.
#' @param download String. Ask the browser to save the file under this name.
#' @export
respond_file <- function(
  path,
  status = 200L,
  headers = list(),
  type = NULL,
  download = NULL
) {
  check_string(path)
  check_string(type, allow_null = TRUE)
  check_string(download, allow_null = TRUE)
  check_status(status)
  if (!file.exists(path) || dir.exists(path)) {
    cli::cli_abort("Can't find file {.path {path}}.")
  }
  headers <- as.list(headers)
  is_type <- tolower(names(headers)) == "content-type"
  type <- type %||% c(unlist(headers[is_type]), guess_type(path))[[1]]
  headers <- c(headers[!is_type], list(`Content-Type` = type))
  if (!is.null(download)) {
    headers[["Content-Disposition"]] <- paste0(
      "attachment; filename*=UTF-8''",
      encodeURIComponent(download)
    )
  }
  body <- list(file = enc2utf8(normalizePath(path)))
  new_response(body, status, headers)
}

#' @rdname respond
#' @param url String. Where to send the client.
#' @export
redirect <- function(url, status = 302L, headers = list()) {
  check_string(url)
  check_number_whole(status, min = 300, max = 399)
  new_response(NULL, status, c(list(Location = url), headers))
}

#' Convert a value to a response
#'
#' doorbell calls `as_response()` on the value a [route()] handler returns.
#' Write a method to return your own classes from handlers.
#'
#' @param x Object to convert. Text and raw vectors become the body, `NULL`
#'   becomes an empty 204 response, 'htmltools' tags become HTML, and other
#'   lists and vectors become JSON.
#' @param ... Not used.
#' @return A [respond()] object. Promises and streams don't change.
#' @examples
#' as_response("hello")
#' as_response(head(mtcars, 2))
#'
#' as_response.lm <- function(x, ...) respond_json(as.list(coef(x)))
#' @export
as_response <- function(x, ...) {
  UseMethod("as_response")
}

#' @export
as_response.default <- function(x, ...) {
  if (is.null(x)) {
    return(new_response(NULL, 204L, list()))
  }
  if (is.character(x) && !is.object(x) && is.null(names(x))) {
    return(respond(x))
  }
  if (is.raw(x)) {
    return(respond(x))
  }
  if (promises::is.promising(x)) {
    return(promises::as.promise(x))
  }
  if (is.function(x) || is.environment(x) || is.language(x)) {
    cli::cli_abort(c(
      "Can't convert {.obj_type_friendly {x}} to a response.",
      i = "Return text, a data frame, a list or {.fn respond}."
    ))
  }
  respond_json(x)
}

#' @export
as_response.doorbell_response <- function(x, ...) x

#' @export
as_response.doorbell_stream <- function(x, ...) x

#' @export
as_response.doorbell_events <- function(x, ...) x

#' @export
as_response.shiny.tag <- function(x, ...) respond_html(x)

#' @export
as_response.shiny.tag.list <- function(x, ...) respond_html(x)

#' @export
as_response.html <- function(x, ...) respond_html(x)

#' @export
print.doorbell_response <- function(x, ...) {
  cat("<response ", x$status, ">\n", sep = "")
  for (name in names(x$headers)) {
    cat("  ", name, ": ", x$headers[[name]], "\n", sep = "")
  }
  if (is.list(x$body)) {
    cat("\n  ", x$body$file, "\n", sep = "")
  } else if (length(x$body) > 0) {
    text <- if (is.raw(x$body)) {
      if (any(x$body == 0)) "" else rawToChar(x$body)
    } else {
      paste(x$body, collapse = "\n")
    }
    cat("\n", substr(text, 1, 500), "\n", sep = "")
  }
  invisible(x)
}

#' Add headers and cookies
#'
#' `set_header()` replaces a header. `set_cookie()` adds a cookie, and
#' `delete_cookie()` tells the browser to forget one.
#'
#' @param response A [respond()] object, any value [as_response()] converts, or
#'   a promise of one.
#' @param name String. Name of the header or cookie.
#' @param value String. Its value. doorbell percent-encodes cookie values, and
#'   `req$cookies()` decodes them.
#' @return The response, or a promise if `response` is a promise.
#' @examples
#' respond("hello") |>
#'   set_header("X-Robots-Tag", "noindex") |>
#'   set_cookie("theme", "dark", max_age = 86400)
#' @export
set_header <- function(response, name, value) {
  check_string(name)
  check_string(value)
  change_response(response, function(x) {
    keep <- tolower(names(x$headers)) != tolower(name)
    x$headers <- c(x$headers[keep], set_names(list(value), name))
    x
  })
}

#' @rdname set_header
#' @param max_age Number. How many seconds the browser keeps the cookie, or
#'   `NULL` to keep it until someone closes the browser.
#' @param path,domain String. Where the browser sends the cookie.
#' @param secure Bool. Send the cookie over HTTPS only?
#' @param http_only Bool. Hide the cookie from scripts in the page?
#' @param same_site String. `"Lax"`, `"Strict"` or `"None"`.
#' @export
set_cookie <- function(
  response,
  name,
  value,
  max_age = NULL,
  path = "/",
  domain = NULL,
  secure = FALSE,
  http_only = TRUE,
  same_site = c("Lax", "Strict", "None")
) {
  check_string(name)
  check_string(value)
  check_number_decimal(max_age, allow_null = TRUE)
  check_string(path)
  check_string(domain, allow_null = TRUE)
  check_bool(secure)
  check_bool(http_only)
  same_site <- arg_match(same_site)
  if (!grepl("^[!#$%&'*+.^_`|~0-9A-Za-z-]+$", name)) {
    cli::cli_abort("{.val {name}} is not a valid cookie name.")
  }
  if (grepl("[;[:cntrl:]]", paste0(path, domain))) {
    cli::cli_abort("{.arg path} and {.arg domain} can't contain {.val ;}.")
  }
  if (grepl("^__(Host|Secure)-", name) && !secure) {
    cli::cli_abort("A cookie named {.val {name}} needs {.code secure = TRUE}.")
  }
  if (same_site == "None" && !secure) {
    cli::cli_abort("{.code same_site = \"None\"} needs {.code secure = TRUE}.")
  }
  cookie <- paste(
    c(
      paste0(name, "=", encodeURIComponent(value)),
      if (!is.null(max_age)) paste0("Max-Age=", format_whole(max_age)),
      paste0("Path=", path),
      if (!is.null(domain)) paste0("Domain=", domain),
      if (secure) "Secure",
      if (http_only) "HttpOnly",
      paste0("SameSite=", same_site)
    ),
    collapse = "; "
  )
  change_response(response, function(x) {
    x$headers <- c(x$headers, list(`Set-Cookie` = cookie))
    x
  })
}

#' @rdname set_header
#' @export
delete_cookie <- function(
  response,
  name,
  path = "/",
  domain = NULL,
  secure = FALSE
) {
  set_cookie(
    response,
    name,
    "",
    max_age = 0,
    path = path,
    domain = domain,
    secure = secure
  )
}

format_whole <- function(x) format(round(x), scientific = FALSE)

change_response <- function(response, change) {
  response <- as_response(response)
  if (promises::is.promise(response)) {
    return(promises::then(response, \(x) change_response(x, change)))
  }
  if (inherits(response, c("doorbell_stream", "doorbell_events"))) {
    response$response <- change(response$response)
    return(response)
  }
  change(response)
}

#' Stop with an error response
#'
#' Call `abort_request()` anywhere in a handler to stop it and send `body` with
#' an error status.
#'
#' @param status Integer. An HTTP status code from 400 to 599.
#' @param body Any value [as_response()] converts. By default, the name of the
#'   status.
#' @return Never returns.
#' @examples
#' find_user <- function(id) {
#'   users <- list(`1` = "ann")
#'   users[[id]] %||% abort_request(404L, list(error = "No such user"))
#' }
#' router() |> route_get("/users/{id}", \(id) find_user(id))
#' @export
abort_request <- function(status, body = NULL) {
  check_number_whole(status, min = 400, max = 599)
  response <- as_response(
    body %||% paste0(status_text(as.integer(status)), "\n")
  )
  response$status <- as.integer(status)
  stop(structure(
    list(
      message = paste("Request stopped with status", status),
      call = NULL,
      response = response
    ),
    class = c("doorbell_abort", "error", "condition")
  ))
}
