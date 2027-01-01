#' Share values with every handler
#'
#' Use `add_state()` for values that you need in the whole app, such as a database
#' connection or a key. Read them from the `state` argument of handlers and layers, a
#' named list.
#'
#' The values are the same for every request. Read what differs between visitors,
#' such as the user, from the [request].
#'
#' You can also read the values in routers you add with [nest_router()]. If such a
#' router has its own value with the same name, you get that one there.
#'
#' @inheritParams route
#' @param ... Named values.
#' @return The router, with the values added.
#' @examples
#' router() |>
#'   add_state(cars = mtcars) |>
#'   route_get("/cars/{name}", \(req, state) state$cars[req$params$name, ])
#' @export
add_state <- function(router, ...) {
  check_router(router)
  values <- list2(...)
  if (length(values) > 0 && !is_named(values)) {
    cli::cli_abort("Name each value, as in {.code db = connection}.")
  }
  router$state <- merge_values(router$state, values)
  router
}

#' Respond when a handler fails
#'
#' Use `set_error_handler()` to choose the response to an error in a handler or a
#' layer. Without it, clients get a plain 500 response without the message, and the
#' error is logged.
#'
#' It applies to every route in the router, and in routers you add with
#' [nest_router()] unless they have their own. It isn't used for [abort_request()],
#' or for a path that matches no route. For that, use [route_fallback()].
#'
#' If the function fails too, clients get the plain 500, and both errors are logged.
#'
#' @inheritParams route
#' @param handler Function, with any of the arguments `req`, `state` and `error`,
#'   the R condition. Return what you can return from a [route()] handler.
#' @return The router, with the handler set.
#' @examples
#' show_error <- function(req, error) {
#'   message(req$path(), ": ", conditionMessage(error))
#'   response(list(error = "Something broke"), status = 500L)
#' }
#'
#' router() |>
#'   route_get("/", \() stop("Out of tea")) |>
#'   set_error_handler(show_error)
#' @export
set_error_handler <- function(router, handler) {
  check_router(router)
  check_function(handler)
  router$on_error <- handler
  router
}
