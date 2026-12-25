#' Share values with every handler
#'
#' `add_context()` names a value that every function in the router can ask for, as
#' an argument: handlers, hooks, and other context values.
#'
#' * A function runs at most once per request, when something asks for its
#'   value. It names arguments as a [route()] handler does, so one value can
#'   build on another.
#' * Any other object is the value itself.
#'
#' If a function returns a promise, doorbell waits for its value before it calls
#' the function that asked.
#'
#' Routers you add with [nest_router()] get the values too. `serve()` stops with
#' an error if a function names something the router doesn't have.
#'
#' An argument named `context` receives a function that looks up a value by
#' name, for code that doesn't know the names in advance.
#'
#' @inheritParams route
#' @param ... Named values and functions.
#' @return The router, with the values added.
#' @seealso [on_request()] to check a value before the handler runs.
#' @examples
#' users <- list(ann = list(name = "Ann", admin = TRUE))
#'
#' current_user <- function(req) users[[req$header("x-user") %||% ""]]
#'
#' router() |>
#'   add_context(user = current_user, greeting = "Hello") |>
#'   route_get("/", \(user, greeting) paste(greeting, user$name))
#' @export
add_context <- function(router, ...) {
  check_router(router)
  values <- list2(...)
  if (length(values) > 0 && !is_named(values)) {
    cli::cli_abort("Name each value, as in {.code user = current_user}.")
  }
  clash <- intersect(names(values), reserved_args)
  if (length(clash) > 0) {
    cli::cli_abort("Rename {.arg {clash}}: doorbell uses that name.")
  }
  for (value in values) {
    if (is.function(value) && is.primitive(value)) {
      cli::cli_abort("Wrap a primitive function in {.code \\(...)}.")
    }
  }
  router$context <- merge_values(router$context, values)
  router
}

#' Run code before a handler or after it
#'
#' A function you pass to `on_request()` runs before the handler of every route
#' in the router. Return `NULL` to continue, or a response to send that and skip
#' the handler.
#'
#' A function you pass to `on_response()` runs afterward, on every response:
#' also on errors, and on what an `on_request()` function returned. It can name
#' `response`. Return `NULL` to keep the response, or another one to send.
#'
#' A function you pass to `on_error()` answers when a handler or a hook fails.
#' It can name `error`, and returns what a handler can. Without it, doorbell
#' logs the error and sends a plain 500 response that doesn't include the
#' message. It doesn't run for [abort_request()].
#'
#' All three can name what a [route()] handler can, except path parameters.
#' They can return a promise.
#'
#' @section Order:
#' It doesn't matter whether you add a route before or after a hook.
#' `on_request()` functions run in the order you add them, and those of an outer
#' router run before those of a router inside it. `on_response()` functions run
#' in the opposite order. A router uses one `on_error()` function, and an inner
#' router's own comes first.
#'
#' @section Connections, files and cached routes:
#' `on_request()` functions also run before a WebSocket or an [event_channel()]
#' opens, and a response refuses the client. `on_response()` functions run only
#' for refused ones.
#'
#' doorbell sends static files and cached responses without calling R. `serve()`
#' stops with an error if a router with `on_request()` has any.
#'
#' @inheritParams route
#' @param f Function.
#' @return The router, with the function added.
#' @seealso [add_context()], [nest_router()]
#' @examples
#' check_token <- function(req) {
#'   if (!identical(req$header("authorization"), "Bearer secret")) {
#'     respond_json(list(error = "Unauthorized"), status = 401L)
#'   }
#' }
#'
#' log_request <- function(req, response) {
#'   message(req$path(), " ", response$status, " ", req$elapsed(), "s")
#' }
#'
#' private <- router() |>
#'   on_request(check_token) |>
#'   route_get("/report", \() mtcars)
#'
#' router() |>
#'   route_get("/health", "ok") |>
#'   nest_router("/private", private) |>
#'   on_response(log_request) |>
#'   on_response(\(response) set_header(response, "X-Robots-Tag", "noindex")) |>
#'   on_error(\(error) respond_json(list(error = "Something broke"), 500L))
#' @export
on_request <- function(router, f) {
  check_router(router)
  check_function(f)
  router$on_request <- c(router$on_request, f)
  router
}

#' @rdname on_request
#' @export
on_response <- function(router, f) {
  check_router(router)
  check_function(f)
  router$on_response <- c(router$on_response, f)
  router
}

#' @rdname on_request
#' @export
on_error <- function(router, f) {
  check_router(router)
  check_function(f)
  router$on_error <- f
  router
}
