#' Let a package answer with live pages
#'
#' For packages such as 'chime', whose pages stay connected to R. An app doesn't
#' call this.
#'
#' `wrap()` replaces the handler of each `GET` route, except those with a `cache`.
#' The new handler returns what the old one returned, or a response in its place.
#' It runs on every request, so keep it short. Every server also answers the
#' routes in `routes`.
#'
#' Call it in `.onLoad()`. It applies to servers that start afterward.
#'
#' @param path String. Where the routes start, such as `"/_chime"`.
#' @param routes A [router()].
#' @param wrap Function with the arguments `handler` and `route`. It returns a
#'   function that receives a [request] and passes it to `handler()`. `route` is a
#'   list:
#' * `state` has the values from [add_state()].
#' * `check(req, page)` runs the layers of the route for `req`, a later request
#'   of the page that `page` asked for. It returns `NULL`, a response that
#'   refuses the request, or a promise of one of them.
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
