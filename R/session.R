#' Remember a visitor
#'
#' After `add_sessions()`, a function that names `session` receives what you
#' stored about the visitor: a named list, empty for a new one.
#' `set_session()` adds or replaces values in it, and `clear_session()` removes
#' them all.
#'
#' The browser keeps the session in an encrypted cookie, so visitors can't read
#' or change it, and it survives a restart of R. A cookie can't be revoked.
#' To let one user in and another out, store an id and look up the user on every
#' request with [add_context()].
#'
#' The cookie holds 4,000 bytes, and stores values as JSON. Scripts in the page
#' can't read it, and other sites can't post a form with it.
#'
#' @section The key:
#' Set the environment variable `DOORBELL_SESSION_KEY`, for example in
#' `.Renviron`, and keep it secret. `create_session_key()` makes one. A new key
#' ends every session. Without a key, doorbell makes one that lasts until R
#' stops.
#'
#' @inheritParams route
#' @param key String. At least 32 characters that nobody can guess.
#' @param max_age Number. How many seconds a session lasts after the last
#'   change to it.
#' @param secure Bool. Send the cookie over HTTPS only? `NULL` means yes for a
#'   request that arrived over HTTPS, which a proxy reports in
#'   `X-Forwarded-Proto`.
#' @param response A [respond()] object, any value [as_response()] converts, or
#'   a promise of one.
#' @param ... Named values. `NULL` removes one.
#' @return `add_sessions()` returns the router. `set_session()` and
#'   `clear_session()` return the response. `create_session_key()` returns a
#'   string.
#' @examples
#' app <- router() |>
#'   add_sessions(key = create_session_key()) |>
#'   route_get("/", \(session) paste("Visits:", session$visits %||% 0)) |>
#'   route_get("/count", \(session) {
#'     redirect("/") |> set_session(visits = (session$visits %||% 0) + 1)
#'   }) |>
#'   route_get("/forget", \() redirect("/") |> clear_session())
#' @export
add_sessions <- function(
  router,
  key = Sys.getenv("DOORBELL_SESSION_KEY"),
  max_age = 7 * 24 * 60 * 60,
  secure = NULL
) {
  check_router(router)
  check_string(key)
  check_seconds(max_age)
  check_bool(secure, allow_null = TRUE)
  if (key == "") {
    key <- create_session_key()
    cli::cli_inform(c(
      "!" = "Sessions end when R stops, because
             {.envvar DOORBELL_SESSION_KEY} is not set.",
      i = "Make a key with {.run doorbell::create_session_key()}."
    ))
  }
  if (nchar(key, "bytes") < 32) {
    cli::cli_abort(c(
      "{.arg key} must have at least 32 characters.",
      i = "Make one with {.fn create_session_key}."
    ))
  }
  router$sessions <- list(key = key, max_age = max_age, secure = secure)
  router
}

#' @rdname add_sessions
#' @export
create_session_key <- function() random_key()

#' @rdname add_sessions
#' @export
set_session <- function(response, ...) {
  values <- list2(...)
  if (length(values) > 0 && !is_named(values)) {
    cli::cli_abort("Name each value, as in {.code user_id = 7}.")
  }
  change_response(response, function(x) {
    x$session <- list(
      clear = isTRUE(x$session$clear),
      values = merge_values(x$session$values, values)
    )
    x
  })
}

#' @rdname add_sessions
#' @export
clear_session <- function(response) {
  change_response(response, function(x) {
    x$session <- list(clear = TRUE, values = list())
    x
  })
}

session_cookie <- "doorbell_session"
max_cookie_bytes <- 4000L

open_session <- function(req, sessions) {
  sealed <- req$cookies()[[session_cookie]]
  if (is.null(sealed)) {
    return(list())
  }
  json <- open_cookie(session_cookie, sealed[[1]], sessions$key)
  if (is.null(json)) {
    return(list())
  }
  stored <- yyjsonr::read_json_str(json)
  # A client can keep a cookie longer than `Max-Age` says.
  if (stored$expires < as.numeric(Sys.time())) list() else stored$values
}

# Turn what set_session() and clear_session() left in a response into a cookie.
seal_session <- function(response, state) {
  sessions <- state$scope$sessions
  changes <- session_changes(response)
  if (is.null(changes) || is.null(sessions)) {
    return(response)
  }
  old <- if (!changes$clear) open_session(state$req, sessions)
  values <- merge_values(old, changes$values)
  values <- values[!vapply(values, is.null, NA)]
  secure <- sessions$secure %||% is_https(state$req)
  response <- change_response(response, function(x) {
    x$session <- NULL
    x
  })
  if (length(values) == 0) {
    return(delete_cookie(response, session_cookie, secure = secure))
  }
  expires <- floor(as.numeric(Sys.time())) + sessions$max_age
  json <- yyjsonr::write_json_str(
    prepare_json(list(expires = expires, values = values)),
    auto_unbox = TRUE,
    digits = -1
  )
  sealed <- seal_cookie(session_cookie, enc2utf8(json), sessions$key)
  if (nchar(sealed, "bytes") > max_cookie_bytes) {
    cli::cli_abort(c(
      "The session is too large for a cookie.",
      i = "Store an id in it, and keep the rest in a database."
    ))
  }
  set_cookie(
    response,
    session_cookie,
    sealed,
    max_age = sessions$max_age,
    secure = secure
  )
}

session_changes <- function(response) {
  if (inherits(response, c("doorbell_stream", "doorbell_events"))) {
    response <- response$response
  }
  .subset2(response, "session")
}

is_https <- function(req) {
  scheme <- req$header("x-forwarded-proto") %||% ""
  identical(trimws(sub(",.*", "", scheme)), "https")
}
