#' Serve plumber2 routes from Rust
#'
#' These add routes that doorbell answers before plumber2 sees the request,
#' for an API running on doorbell (see [mask_plumber2()]). Everything else is
#' handled by plumber2 exactly as before.
#'
#' * `api_cache()` caches an endpoint's successful (2xx) responses to `GET`
#'   and `HEAD` for `seconds`, keyed by path and query string. The first
#'   request runs plumber2 as normal; repeats are answered from memory
#'   without involving R. If many requests miss at once, plumber2 runs once.
#' * `api_fixed()` answers with a [fixed_response()].
#' * `api_channel()` streams an [sse_channel()]: clients subscribe without
#'   involving R, and `channel$publish()` reaches all of them.
#'
#' In annotated files, `#* @cache 60` under a route caches it the same way.
#'
#' Paths use plumber2's syntax (`/users/<id>`). Routes take effect when the
#' API starts.
#'
#' @param api A plumber2 API.
#' @param method An HTTP method.
#' @param path The path, as written for plumber2.
#' @param seconds How long to keep a cached response.
#' @param response A [fixed_response()].
#' @param channel An [sse_channel()].
#' @return The API, so calls can be piped.
#' @examples
#' \dontrun{
#' library(plumber2)
#' doorbell::mask_plumber2()
#' news <- doorbell::sse_channel()
#' api() |>
#'   api_get("/penguins", function() datasets::penguins) |>
#'   doorbell::api_cache("GET", "/penguins", 60) |>
#'   doorbell::api_fixed("GET", "/health", doorbell::fixed_response("ok")) |>
#'   doorbell::api_channel("/news", news) |>
#'   api_run(port = 8080)
#' }
#' @export
api_cache <- function(api, method, path, seconds) {
  if (
    !is.numeric(seconds) ||
      length(seconds) != 1 ||
      is.na(seconds) ||
      seconds <= 0
  ) {
    stop("`seconds` must be a positive number.", call. = FALSE)
  }
  add_front_route(
    api,
    front_route(method, plumber2_path(path), cache = seconds)
  )
}

#' @rdname api_cache
#' @export
api_fixed <- function(api, method, path, response) {
  if (!inherits(response, "doorbell_fixed")) {
    stop("`response` must be a fixed_response().", call. = FALSE)
  }
  add_front_route(
    api,
    front_route(method, plumber2_path(path), handler = response)
  )
}

#' @rdname api_cache
#' @export
api_channel <- function(api, path, channel) {
  if (!inherits(channel, "SseChannel")) {
    stop("`channel` must be an sse_channel().", call. = FALSE)
  }
  add_front_route(
    api,
    front_route("GET", plumber2_path(path), handler = channel)
  )
}

add_front_route <- function(api, route) {
  if (!inherits(api, "Fire")) {
    stop("`api` must be a plumber2 API or fiery app.", call. = FALSE)
  }
  routes <- api$get_data("doorbell_routes")
  api$set_data("doorbell_routes", c(routes, list(route)))
  invisible(api)
}

# plumber2's `/users/<id>` and `/users/<id:int>` become `/users/{id}`; a
# trailing `*` becomes a catch-all.
plumber2_path <- function(path) {
  path <- gsub("<([^:>]+)(:[^>]*)?>", "{\\1}", path)
  sub("/\\*$", "/{*rest}", path)
}

# plumber2 annotation tags: `@sse` (see sse_handler()) and `@cache`.
register_plumber2_tag <- function(...) {
  add_tag <- getExportedValue("plumber2", "add_plumber2_tag")
  add_tag("sse", function(block, call, tags, values, env) {
    block$handler <- sse_handler(block$handler)
    block
  })
  add_tag("cache", function(block, call, tags, values, env) {
    seconds <- suppressWarnings(as.numeric(trimws(values[[which(
      tags == "cache"
    )[1]]])))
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
  for (endpoint in block$endpoints) {
    for (path in endpoint$path) {
      api_cache(api, endpoint$method, paste0(prefix, path), block$doorbell_cache)
    }
  }
  api
}
