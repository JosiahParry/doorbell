#' Run a package that uses 'httpuv' on doorbell
#'
#' Use `mask_httpuv()` to replace the 'httpuv' functions that `pkg` imports, and
#' run its servers on doorbell. Use `unmask_httpuv()` to put the originals back.
#' Servers that you already started aren't affected.
#'
#' The namespace of the package is changed for the rest of the session. Use
#' `mask_httpuv("httpuv")` to change 'httpuv' itself, and with it
#' `httpuv::startServer()` calls in every package.
#'
#' @param pkg String. A package that imports from 'httpuv'.
#' @return The names of the replaced functions, invisibly.
#' @seealso [mask_shiny()] and the other wrappers for tested frameworks.
#' @examplesIf rlang::is_installed("fiery")
#' print(mask_httpuv("fiery"))
#' unmask_httpuv("fiery")
#' @export
mask_httpuv <- function(pkg) {
  env <- mask_target(pkg)
  masked <- .doorbell$masked[[pkg]]
  if (is.null(masked)) {
    masked <- list()
  }
  ours <- getNamespaceExports("doorbell")
  candidates <- if (pkg == "httpuv") {
    getNamespaceExports("httpuv")
  } else {
    ls(env, all.names = TRUE)
  }
  for (name in intersect(candidates, ours)) {
    original <- get(name, envir = env)
    from_httpuv <- is.function(original) &&
      identical(environmentName(environment(original)), "httpuv")
    if (!from_httpuv && is.null(masked[[name]])) {
      next
    }
    if (is.null(masked[[name]])) {
      masked[[name]] <- original
    }
    rebind(env, name, getExportedValue("doorbell", name))
  }
  .doorbell$masked[[pkg]] <- masked
  invisible(names(masked))
}

# Where `pkg` finds its httpuv functions: its imports, or for "httpuv"
# itself, the namespace that `httpuv::fn()` reads from.
mask_target <- function(pkg) {
  if (pkg == "httpuv") {
    asNamespace("httpuv")
  } else {
    parent.env(asNamespace(pkg))
  }
}

#' @rdname mask_httpuv
#' @export
unmask_httpuv <- function(pkg) {
  masked <- .doorbell$masked[[pkg]]
  if (is.null(masked)) {
    return(invisible(character()))
  }
  env <- mask_target(pkg)
  for (name in names(masked)) {
    rebind(env, name, masked[[name]])
  }
  .doorbell$masked[[pkg]] <- NULL
  invisible(names(masked))
}

#' Run a web framework on doorbell
#'
#' Call one of these before you start an app, to serve it with doorbell instead of
#' 'httpuv'. You don't have to change the app.
#'
#' `mask_plumber2()` is also for 'fiery', which 'plumber2' runs on. With
#' `mask_ambiorix()`, 'httpuv' is changed for every package in the session.
#'
#' # Differences from 'httpuv'
#'
#' * Malformed requests that 'httpuv' accepts are rejected, such as a raw backslash
#'   in the path.
#' * Range requests work for static files.
#' * There is one more field in the Rook environment, `doorbell.request`.
#'
#' @param cache_page Number. Seconds to cache the page from `ui`, or `NULL`. Leave
#'   it `NULL` if `ui` is a function and you read the request in it.
#' @return The names of the replaced functions, invisibly.
#' @seealso [api_cache()] and [send_stream()] for 'plumber2' apps on doorbell.
#' @examplesIf rlang::is_installed("shiny")
#' mask_shiny()
#'
#' app <- shiny::shinyApp(
#'   ui = shiny::fluidPage("Hello from doorbell"),
#'   server = function(input, output) NULL
#' )
#' if (interactive()) {
#'   shiny::runApp(app)
#' }
#'
#' unmask_httpuv("shiny")
#' @export
mask_fiery <- function() {
  mask_httpuv(require_framework("fiery"))
}

#' @rdname mask_fiery
#' @export
mask_plumber2 <- function() {
  require_framework("plumber2")
  mask_fiery()
}

#' @rdname mask_fiery
#' @export
mask_shiny <- function(cache_page = NULL) {
  pkg <- require_framework("shiny")
  if (!is.null(cache_page)) {
    check_seconds(cache_page)
  }
  replaced <- mask_httpuv(pkg)
  if (!is.null(cache_page)) {
    rebind(mask_target(pkg), "startServer", function(host, port, app, ...) {
      app$doorbellRoutes <- list(front_route("GET", "/", cache = cache_page))
      startServer(host, port, app, ...)
    })
  }
  invisible(replaced)
}

#' @rdname mask_fiery
#' @export
mask_ambiorix <- function() {
  # ambiorix calls httpuv::fn(), so it imports nothing to replace.
  require_framework("ambiorix")
  mask_httpuv("httpuv")
}

require_framework <- function(pkg) {
  check_installed(pkg)
  pkg
}

rebind <- function(env, name, value) {
  locked <- bindingIsLocked(name, env)
  if (locked) {
    unlockBinding(name, env)
    on.exit(lockBinding(name, env))
  }
  assign(name, value, envir = env)
}
