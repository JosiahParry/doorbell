#' Let a package answer with live pages
#'
#' For packages such as 'chime', whose pages stay connected to R. An app doesn't
#' call this.
#'
#' `wrap()` replaces the handler of each `GET` route, except those with a `cache`.
#' The new handler returns what the old one returned, or a response in its place.
#' It runs on every request, so keep it short. Every server also answers the
#' routes in `routes`, without the app's hooks.
#'
#' Call it in `.onLoad()`. It applies to servers that start afterward.
#'
#' @param path String. Where the routes start, such as `"/_chime"`.
#' @param routes A [router()].
#' @param wrap Function with the arguments `handler` and `details`. It returns a
#'   function with the arguments `req`, `params` and `state = NULL`, and passes them to
#'   `handler()`. `details()` takes the same ones, and returns a list of two
#'   functions:
#' * `context(name, default)` looks up a value from [add_context()].
#' * `check(req)` runs the `on_request()` functions of the route for
#'   a later request of the same page. It returns `NULL`, a response that refuses the request, or a promise
#'   of one of them.
#' @return `NULL`, invisibly.
#' @keywords internal
#' @export
register_pages <- function(path, routes, wrap) {
  check_path(path)
  check_router(routes)
  check_function(wrap)
  .doorbell$pages <- list(
    routes = nest_router(router(), path, routes),
    wrap = wrap
  )
  invisible()
}
