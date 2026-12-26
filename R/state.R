#' Share values with every handler
#'
#' Use `add_state()` for values that the whole app shares, such as a database
#' connection or a key. You get them as a named list in the `state` argument of
#' handlers and layers.
#'
#' The values are the same for every request. Read what differs between visitors,
#' such as the user, from the [request].
#'
#' Handlers in routers you add with [nest_router()] get the values too. If such a
#' router has its own value with the same name, they get that one.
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

#' Answer when a handler fails
#'
#' Use `set_error_handler()` to choose the response to an error in a handler or a
#' layer. Without it, doorbell logs the error and sends a plain 500 response that
#' doesn't include the message.
#'
#' It applies to every route in the router, and in routers you add with
#' [nest_router()] unless they have their own. It doesn't run for
#' [abort_request()], or for a path that matches no route. For that, use
#' [route_fallback()].
#'
#' If the function fails too, doorbell sends the plain 500. Both errors are logged.
#'
#' @inheritParams route
#' @param handler Function, with any of the arguments `req`, `state` and `error`,
#'   the R condition. It returns what a [route()] handler can.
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
