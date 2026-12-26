#' Run a package that uses 'httpuv' on doorbell
#'
#' `mask_httpuv()` replaces the 'httpuv' functions that `pkg` imports with
#' doorbell's versions, so its servers run on doorbell. `unmask_httpuv()` puts
#' the originals back. Neither affects a server that you already started.
#'
#' This changes the namespace of a loaded package for the rest of the session.
#' `mask_httpuv("httpuv")` changes 'httpuv' itself, which also redirects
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
#' Call one of these before you start an app, and doorbell serves the app
#' instead of 'httpuv'. You don't have to change the app.
#'
#' `mask_plumber2()` is also for 'fiery', which 'plumber2' runs on.
#' `mask_ambiorix()` changes 'httpuv' for every package in the session.
#'
#' # Differences from 'httpuv'
#'
#' * doorbell rejects malformed requests that 'httpuv' accepts, such as a raw
#'   backslash in the path.
#' * Static files support range requests.
#' * The Rook environment has one more field, `doorbell.request`.
#'
#' @param cache_page Number. Seconds to cache the page 'shiny' builds from `ui`,
#'   or `NULL`. Leave it `NULL` if `ui` is a function that reads the request.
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
