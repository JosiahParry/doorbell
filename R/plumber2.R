#' Answer 'plumber2' routes from 'Rust'
#'
#' These answer a path before 'plumber2' sees the request. Call
#' [mask_plumber2()] first, and add them before you start the API.
#'
#' * `api_cache()` keeps successful `GET` responses in memory, with the rules
#'   in [route()]. In an annotated file, `#* @cache 60` does the same for the
#'   route below it.
#' * `api_respond()` always sends the same response.
#' * `api_channel()` subscribes clients to an [event_channel()].
#'
#' @param api A 'plumber2' API.
#' @param method String. An HTTP method.
#' @param path String. A path in 'plumber2' syntax, such as `"/users/<id>"`.
#' @param seconds Number. How long to keep a response.
#' @param response Any value [as_response()] converts.
#' @param channel An [event_channel()].
#' @return The API.
#' @examplesIf rlang::is_installed("plumber2")
#' library(plumber2)
#' news <- event_channel()
#'
#' api() |>
#'   api_get("/cars", function() mtcars) |>
#'   api_cache("GET", "/cars", seconds = 60) |>
#'   api_respond("GET", "/health", "ok") |>
#'   api_channel("/news", news)
#' @export
api_cache <- function(api, method, path, seconds) {
  check_seconds(seconds)
  add_front_route(api, method, path, cache = seconds)
}

#' @rdname api_cache
#' @export
api_respond <- function(api, method, path, response) {
  response <- as_response(response)
  if (!inherits(response, "doorbell_response")) {
    cli::cli_abort("{.arg response} can't be a stream or promise.")
  }
  add_front_route(api, method, path, encode_response(response))
}

#' @rdname api_cache
#' @export
api_channel <- function(api, path, channel) {
  if (!inherits(channel, "SseChannel")) {
    stop_input_type(channel, "an event channel")
  }
  add_front_route(api, "GET", path, channel)
}

add_front_route <- function(
  api,
  method,
  path,
  handler = NULL,
  cache = NULL,
  call = caller_env()
) {
  if (!inherits(api, "Fire")) {
    stop_input_type(api, "a plumber2 API or fiery app", call = call)
  }
  check_string(method, call = call)
  check_path(path, call = call)
  route <- front_route(method, plumber2_path(path), handler, cache)
  api$set_data(
    "doorbell_routes",
    c(api$get_data("doorbell_routes"), list(route))
  )
  invisible(api)
}

# `/users/<id>` and `/users/<id:int>` become `/users/{id}`, and a trailing `*`
# matches the rest of the path.
plumber2_path <- function(path) {
  path <- gsub("<([^:>]+)(:[^>]*)?>", "{\\1}", path)
  sub("/\\*$", "/{*rest}", path)
}

# Give 'plumber2' annotations the `@sse` and `@cache` tags.
register_plumber2_tag <- function(...) {
  add_tag <- getExportedValue("plumber2", "add_plumber2_tag")
  add_tag("sse", function(block, call, tags, values, env) {
    block$handler <- handle_events(block$handler)
    block
  })
  add_tag("cache", function(block, call, tags, values, env) {
    value <- values[[which(tags == "cache")[1]]]
    seconds <- suppressWarnings(as.numeric(trimws(value)))
    if (is.na(seconds) || seconds <= 0) {
      stop("`@cache` needs a positive number of seconds.", call. = FALSE)
    }
    block$doorbell_cache <- seconds
    class(block) <- c("doorbell_cached_block", class(block))
    block
  })
  registerS3method(
    "apply_plumber2_block",
    "doorbell_cached_block",
    apply_cached_block,
    envir = asNamespace("plumber2")
  )
}

apply_cached_block <- function(block, api, route_name, root, ...) {
  api <- NextMethod()
  prefix <- if (is.null(root) || root == "/") "" else sub("/$", "", root)
  add_cache <- function(endpoint) {
    for (path in endpoint$path) {
      api_cache(
        api,
        endpoint$method,
        paste0(prefix, path),
        block$doorbell_cache
      )
    }
  }
  lapply(block$endpoints, add_cache)
  api
}
