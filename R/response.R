#' Build a response
#'
#' A handler can return a value, and doorbell converts it with [as_response()].
#' Use `response()` to choose the status, the headers, or the format.
#'
#' * `response()` sends any object
#' * `response_file()` sends a file without reading it into R
#' * `redirect()` sends the client to another URL
#'
#' @section The content type:
#' Without a `content_type`, doorbell chooses it from the body: text is
#' `text/plain`, 'htmltools' tags are `text/html`, a raw vector is
#' `application/octet-stream`, and any other object is `application/json`.
#'
#' With a `content_type`, doorbell writes the body in that format: JSON, HTML,
#' or one you added with [register_content_type()]. It sends text and raw
#' vectors as they are, so you can also write the body yourself.
#'
#' In JSON, a vector of length one is a single value, unless you wrap it in
#' [base::I()]. `1L` is written as `1`, and `1` as `1.0`. Row names of a data frame
#' aren't included.
#'
#' @param body Any object, or `NULL` for no body. doorbell joins the elements of
#'   a character vector with newlines.
#' @param status Integer. The HTTP status code.
#' @param headers Named list. Response headers.
#' @param content_type String. The `Content-Type`, or `NULL` to choose it from
#'   the body, or from the extension of a file.
#' @return A response, for a [route()] handler to return.
#' @seealso [set_header()], [set_cookie()], [abort_request()]
#' @examples
#' response("Created", status = 201L)
#' response(list(id = 1, tags = c("a", "b")))
#' response("<h1>Hello</h1>", content_type = "text/html")
#' redirect("/login")
#' @export
response <- function(
  body = NULL,
  status = 200L,
  headers = list(),
  content_type = NULL
) {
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
  if (!is.null(content_type)) {
    if (!is_string(content_type)) {
      check_string(content_type)
    }
    if (length(headers) > 0) {
      headers <- headers[tolower(names(headers)) != "content-type"]
    }
    if (!is.null(body) && !is.raw(body)) {
      # R sends text as UTF-8. Matching text costs more than the rest of this
      # function, so the usual types skip it.
      content_type <- switch(
        content_type,
        "text/plain" = "text/plain; charset=UTF-8",
        "text/html" = html_type,
        "application/json" = content_type,
        {
          lower <- tolower(content_type)
          if (
            startsWith(lower, "text/") && !grepl("charset", lower, fixed = TRUE)
          ) {
            content_type <- sprintf("%s; charset=UTF-8", content_type)
          }
          content_type
        }
      )
    }
    headers[["Content-Type"]] <- content_type
    # Plain text needs no more work.
    if (is.character(body) && is.null(attributes(body))) {
      return(new_response(body, status, headers))
    }
  }
  if (is.object(body)) {
    if (is_response(body) || is_promising(body)) {
      cli::cli_abort("{.arg body} can't be {.obj_type_friendly {body}}.")
    }
    if (is.null(header_type(headers)) && !is_text(body)) {
      # The class may have its own method.
      x <- as_response(body)
      if (!inherits(x, "doorbell_response")) {
        cli::cli_abort("{.arg body} can't be {.obj_type_friendly {body}}.")
      }
      if (!missing(status)) {
        x$status <- as.integer(status)
      }
      x$headers <- merge_values(x$headers, headers)
      return(x)
    }
  }
  build_response(body, status, headers)
}

new_response <- function(body, status, headers) {
  x <- list(status = as.integer(status), headers = headers, body = body)
  class(x) <- "doorbell_response"
  x
}

# Text and bytes are ready to send. reply() encodes any other object, because
# the router has the serializers.
build_response <- function(body, status = 200L, headers = list(), type = NULL) {
  if (is.null(body)) {
    return(new_response(NULL, status, headers))
  }
  given <- if (length(headers) > 0L) header_type(headers)
  type <- given %||% type
  if (is.character(body) && is_text(body)) {
    inferred <- "text/plain; charset=UTF-8"
    if (is.object(body)) {
      body <- as.character(body)
    }
  } else if (is.raw(body)) {
    inferred <- "application/octet-stream"
  } else {
    no_json <- is.function(body) || is.environment(body) || is.language(body)
    if (is.null(type) && no_json) {
      cli::cli_abort(
        c(
          "Can't convert {.obj_type_friendly {body}} to a response.",
          i = "Return text, a data frame or a list, or set {.arg content_type}
               in {.fn response}."
        ),
        call = NULL
      )
    }
    inferred <- "application/json"
    # `structure()` costs more than the rest of the function.
    body <- list(object = body)
    class(body) <- "doorbell_object"
  }
  if (is.null(given)) {
    headers[["Content-Type"]] <- type %||% inferred
  }
  new_response(body, status, headers)
}

is_text <- function(x) {
  is.character(x) &&
    is.null(names(x)) &&
    is.null(dim(x)) &&
    !(is.object(x) && inherits(x, c("AsIs", "html")))
}

html_type <- "text/html; charset=UTF-8"

check_status <- function(status, call = caller_env()) {
  check_number_whole(status, min = 200, max = 599, call = call)
}

#' @rdname response
#' @param path String. The file to send.
#' @param download String. Ask the browser to save the file under this name.
#' @export
response_file <- function(
  path,
  status = 200L,
  headers = list(),
  content_type = NULL,
  download = NULL
) {
  check_string(path)
  check_string(content_type, allow_null = TRUE)
  check_string(download, allow_null = TRUE)
  check_status(status)
  if (!file.exists(path) || dir.exists(path)) {
    cli::cli_abort("Can't find file {.path {path}}.")
  }
  headers <- as.list(headers)
  is_type <- tolower(names(headers)) == "content-type"
  content_type <- content_type %||%
    c(unlist(headers[is_type]), guess_type(path))[[1]]
  headers <- c(headers[!is_type], list(`Content-Type` = content_type))
  if (!is.null(download)) {
    headers[["Content-Disposition"]] <- sprintf(
      "attachment; filename*=UTF-8''%s",
      encodeURIComponent(download)
    )
  }
  body <- list(file = enc2utf8(normalizePath(path)))
  new_response(body, status, headers)
}

#' @rdname response
#' @param url String. Where to send the client.
#' @export
redirect <- function(url, status = 302L, headers = list()) {
  check_string(url)
  check_number_whole(status, min = 300, max = 399)
  # A URL has only ASCII characters, and no spaces.
  if (grepl("[^!-~]", url, perl = TRUE)) {
    url <- enc2utf8(url)
    odd <- gregexpr("[^\\x01-\\x7f]+| +", url, perl = TRUE)
    regmatches(url, odd) <- lapply(regmatches(url, odd), encodeURIComponent)
  }
  new_response(NULL, status, c(list(Location = url), headers))
}

#' Convert a value to a response
#'
#' doorbell calls `as_response()` on the value a [route()] handler returns.
#' Write a method to return your own classes from handlers.
#'
#' @param x Object to convert. Text and raw vectors are sent as they are, `NULL`
#'   as an empty 204 response, 'htmltools' tags as HTML, and other lists and
#'   vectors as JSON.
#' @param ... Not used.
#' @return A [response()] object. Promises and streams don't change.
#' @examples
#' as_response("hello")
#' as_response(head(mtcars, 2))
#'
#' as_response.lm <- function(x, ...) response(as.list(coef(x)))
#' @export
as_response <- function(x, ...) {
  UseMethod("as_response")
}

#' @export
as_response.default <- function(x, ...) {
  if (is.null(x)) {
    return(new_response(NULL, 204L, list()))
  }
  if (is_promising(x)) {
    return(promises::as.promise(x))
  }
  build_response(x)
}

#' @export
as_response.doorbell_response <- function(x, ...) x

#' @export
as_response.doorbell_stream <- function(x, ...) x

#' @export
as_response.doorbell_events <- function(x, ...) x

#' @export
as_response.shiny.tag <- function(x, ...) {
  build_response(x, type = html_type)
}

#' @export
as_response.shiny.tag.list <- as_response.shiny.tag

#' @export
as_response.html <- as_response.shiny.tag

#' @export
print.doorbell_response <- function(x, ...) {
  cat("<response ", x$status, ">\n", sep = "")
  for (name in names(x$headers)) {
    cat("  ", name, ": ", x$headers[[name]], "\n", sep = "")
  }
  if (inherits(x$body, "doorbell_object")) {
    can_write <- tryCatch(encode_response(x), error = \(e) NULL)
    x$body <- can_write$body %||% obj_type_friendly(x$body$object)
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
#' `delete_cookie()` deletes one.
#'
#' @param response A [response()] object, any value [as_response()] converts, or
#'   a promise of one.
#' @param name String. Name of the header or cookie.
#' @param value String. Its value. doorbell percent-encodes cookie values, and
#'   `req$cookies()` decodes them.
#' @return The response, or a promise if `response` is a promise.
#' @examples
#' response("hello") |>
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
#' @param max_age Number. How many seconds until the cookie expires, or `NULL` to
#'   delete it when someone closes the browser.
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
  # The check costs more than the rest of the function, so skip the default.
  same_site <- if (missing(same_site)) "Lax" else arg_match(same_site)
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
  cookie <- cookie_header(
    name,
    value,
    max_age,
    path,
    domain,
    secure,
    http_only,
    same_site
  )
  add_cookie(response, cookie)
}

cookie_header <- function(
  name,
  value,
  max_age = NULL,
  path = "/",
  domain = NULL,
  secure = FALSE,
  http_only = TRUE,
  same_site = "Lax"
) {
  sprintf(
    "%s=%s%s; Path=%s%s%s%s; SameSite=%s",
    name,
    encodeURIComponent(value),
    if (is.null(max_age)) "" else sprintf("; Max-Age=%.0f", max_age),
    path,
    if (is.null(domain)) "" else sprintf("; Domain=%s", domain),
    if (secure) "; Secure" else "",
    if (http_only) "; HttpOnly" else "",
    same_site
  )
}

add_cookie <- function(response, cookie) {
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
#' router() |> route_get("/users/{id}", \(req) find_user(req$params$id))
#' @export
abort_request <- function(status, body = NULL) {
  check_number_whole(status, min = 400, max = 599)
  response <- as_response(
    body %||% sprintf("%s\n", status_text(as.integer(status)))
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
