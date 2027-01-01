#' Requests
#'
#' Write a [route()] handler or layer with the argument `req` to read the request.
#' Each part is decoded only when you read it.
#'
#' * `req$params`: the path parameters, as a named list. They are strings, unless
#'   the path has a type, as in `{id:int}`. See [route()].
#' * `req$query`: the decoded query string, as a named list. For a repeated key,
#'   the value is a longer vector.
#' * `req$body`: the decoded body. See below.
#' * `req$session`: the values from [set_session()], as a named list. Call
#'   [add_sessions()] first.
#' * `req$method()`: the HTTP method, such as `"GET"`
#' * `req$path()`: the path, still percent-encoded
#' * `req$header(name)`: one header, or `NULL`. Names aren't case-sensitive.
#' * `req$headers()`: every header, as a named character vector
#' * `req$cookies()`: the cookies, as a named list
#' * `req$query_string()`: the query string with its `?`, or `""`
#' * `req$body_raw()`: the body, as a raw vector
#' * `req$body_length()`: the size of the body in bytes
#' * `req$elapsed()`: seconds since the request arrived
#' * `req$remote_addr()`, `req$remote_port()`: the client's address
#'
#' @section The body:
#' The type of `req$body` depends on the `Content-Type`:
#' * JSON: the R object from [yyjsonr::read_json_raw()]. An object is a named
#'   list, an array of numbers or strings is a vector, and an array of objects is
#'   a data frame. `$` fails on a vector, so check `is.list(req$body)` first.
#' * a form: a named list. A text field is a string, and a repeated field is a
#'   longer vector. A file is a list of `name`, `type` and `content`, a raw
#'   vector. A field with several files is a list of those.
#' * text: a string
#' * a type from [register_content_type()]: the value of your function
#' * anything else: a raw vector
#'
#' To read a large body in chunks instead, use [stream_request()].
#'
#' For an empty body, `req$body` is `NULL`. If you read a body that isn't valid for
#' its `Content-Type`, or JSON with more than 500 levels, the client gets a 400
#' response.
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

# The arguments are the request: R computes each default when somebody reads it,
# once. `.ptr` is the request that 'Rust' made.
new_request <- function(
  .ptr,
  params,
  .route,
  query = .ptr$query_params(),
  # A function keeps its variables out of the request.
  body = (function() {
    bytes <- .ptr$body()
    if (length(bytes) == 0) {
      return(NULL)
    }
    content_type <- .ptr$header("content-type") %||% ""
    type <- media_type(content_type)
    refuse <- function(text) abort_request(400L, sprintf("The body %s\n", text))
    deserialize <- .route$types[[type]]$deserialize
    if (!is.null(deserialize)) {
      tryCatch(deserialize(bytes), error = function(e) {
        if (inherits(e, "doorbell_abort")) {
          stop(e)
        }
        # The mistake may be in the function, not in the body.
        message("doorbell: can't read ", type, ": ", conditionMessage(e))
        refuse(paste("is not valid", type))
      })
    } else if (is_json_type(type)) {
      if (nests_deeper(bytes, 500L)) {
        refuse("nests too deeply")
      }
      tryCatch(
        yyjsonr::read_json_raw(bytes),
        error = \(e) refuse("is not valid JSON")
      )
    } else if (type == "application/x-www-form-urlencoded") {
      tryCatch(parse_form_body(bytes), error = \(e) {
        refuse("is not a valid form")
      })
    } else if (type == "multipart/form-data") {
      parts <- tryCatch(
        parse_multipart(bytes, content_type),
        error = \(e) refuse("is not a valid form")
      )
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
    } else if (startsWith(type, "text/")) {
      decode_text(bytes)
    } else {
      bytes
    }
  })(),
  session = {
    if (is.null(.route$sessions)) {
      cli::cli_abort(
        "Call {.fn add_sessions} on the router to use {.code req$session}.",
        call = NULL
      )
    }
    if (.route$is_cached) {
      cli::cli_abort(
        c(
          "The cached route {.val {(.route$path)}} can't use {.code req$session}.",
          i = "The cache sends one response to every visitor."
        ),
        call = NULL
      )
    }
    open_session(.ptr, .route$sessions)
  },
  query_string = \() .ptr$query(),
  body_raw = \() .ptr$body(),
  body_length = \() .ptr$body_length(),
  method = \() .ptr$method(),
  path = \() .ptr$path(),
  header = \(name) .ptr$header(name),
  headers = \() .ptr$headers(),
  cookies = \() .ptr$cookies(),
  elapsed = \() .ptr$elapsed(),
  remote_addr = \() .ptr$remote_addr(),
  remote_port = \() .ptr$remote_port()
) {
  # The event loop reuses its variables for the next request.
  force(.ptr)
  force(params)
  environment()
}

#' Read a request body in chunks
#'
#' Use `stream_request()` in a [route()] to read a large upload in chunks, without
#' having all of it in memory. R can send other responses between the chunks.
#'
#' Write the handler with the argument `stream`, and those of any [route()] handler.
#' Call `stream$next_chunk()` to get a promise of:
#' * a raw vector of at most 1 MB
#' * `NULL` after the last chunk
#'
#' The promise fails if the client leaves or you stop the server before the end of
#' the body, and after you send the response.
#'
#' To wait for each chunk in a loop, write the handler with `coro::async()`, as in
#' the example. Return the response from it.
#'
#' * The next part of the upload is read only when you call `next_chunk()`, so memory
#'   use stays low in slow code.
#' * Use layers to reject an upload before the body is read.
#' * `req$body` is `NULL` in the handler and in its layers.
#' * The fields and files of a form are all in one body. To get only the file, send it
#'   as the whole body, as in `fetch("/import", { method: "POST", body: file })`.
#' * For a body larger than the option `doorbell.max_body_bytes`, the client gets a
#'   413 response.
#' * You can't use `stream_request()` for `GET` and `HEAD` routes.
#'
#' @param handler Function with the argument `stream`. Return the response or a
#'   promise.
#' @return A handler, for [route()] or [route_fallback()].
#' @seealso [stream_response()] to send a response in chunks.
#' @examplesIf rlang::is_installed("coro")
#' save_upload <- coro::async(function(req, stream) {
#'   path <- tempfile()
#'   file <- file(path, open = "wb")
#'   on.exit(close(file))
#'   chunk <- await(stream$next_chunk())
#'   while (!is.null(chunk)) {
#'     writeBin(chunk, file)
#'     chunk <- await(stream$next_chunk())
#'   }
#'   "Received"
#' })
#'
#' router() |> route_post("/import", stream_request(save_upload))
#' @export
stream_request <- function(handler) {
  check_function(handler)
  structure(handler, class = c("doorbell_stream_request", class(handler)))
}
