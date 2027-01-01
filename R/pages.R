#' Add live pages from a package
#'
#' For packages such as 'chime', whose pages stay connected to R. An app doesn't
#' call this.
#'
#' Use `wrap()` to replace the handler of each `GET` route, except those with a
#' `cache`. Return what the old handler returned, or a response in its place. The new
#' handler is called for every request, so keep it short. The routes in `routes` are
#' added to every server.
#'
#' Call it in `.onLoad()`. It applies to servers that you start afterward.
#'
#' @param path String. Where the routes start, such as `"/_chime"`.
#' @param routes A [router()].
#' @param wrap Function with the arguments `handler` and `route`. Return a function
#'   of a [request] that passes it to `handler()`. `route` is a list:
#' * `state` is the list of values from [add_state()].
#' * `check(req, page)` is a function to run the layers of the route for `req`, a
#'   later request of the page that `page` asked for. The value is `NULL`, a response
#'   to reject the request, or a promise of one of them.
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
