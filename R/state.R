#' Share values with every handler
#'
#' `add_state()` stores values that the whole app shares, such as a database
#' connection or a key. A handler or layer that names a `state` argument
#' receives them as a named list.
#'
#' Every request gets the same values. Read what differs between visitors, such
#' as the user, from the [request].
#'
#' Routers you add with [nest_router()] get the values too. If one of them has
#' its own value with the same name, its handlers get that one.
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
#' `set_error_handler()` chooses the response to an error in a handler or a
#' layer. Without it, doorbell logs the error and sends a plain 500 response that
#' doesn't include the message.
#'
#' It covers every route in the router, and those of routers you add with
#' [nest_router()] unless they have their own. It doesn't run for
#' [abort_request()], or for a path that matches no route, which
#' [route_fallback()] answers.
#'
#' If the function fails too, the client gets the plain 500. doorbell logs both
#' errors.
#'
#' @inheritParams route
#' @param handler Function. It can name `req`, `state` and `error`, the R
#'   condition, and returns what a [route()] handler can.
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
