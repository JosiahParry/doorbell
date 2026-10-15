#' Run a package that imports httpuv on doorbell
#'
#' `mask_httpuv()` rebinds the httpuv functions that `pkg` imports (such as
#' `startServer()` and `service()`) to their doorbell equivalents, so the
#' package's servers run on doorbell without code changes. `unmask_httpuv()`
#' restores the originals. Servers already running are not affected.
#'
#' This is experimental and meant for trying doorbell with existing frameworks;
#' it changes another package's namespace at runtime. It covers functions `pkg`
#' imports. `mask_httpuv("httpuv")` instead rebinds inside httpuv itself, which
#' also redirects `httpuv::fn()` calls, for every package in the session.
#'
#' @param pkg Name of a loaded package that imports from httpuv.
#' @return The names of the rebound functions, invisibly.
#' @examples
#' \dontrun{
#' mask_httpuv("fiery")
#' app <- fiery::Fire$new()
#' app$ignite() # now served by doorbell
#' unmask_httpuv("fiery")
#' }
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
  if (pkg == "shiny") {
    .doorbell$front_extra <- NULL
  }
  invisible(names(masked))
}

#' Run a web framework on doorbell
#'
#' Convenience wrappers around [mask_httpuv()] for the frameworks doorbell has
#' been tested with. Call one before starting the app. plumber2 runs on fiery,
#' so `mask_plumber2()` masks fiery. ambiorix calls `httpuv::fn()` directly, so
#' `mask_ambiorix()` masks httpuv itself, for every package in the session.
#'
#' @param cache_page Seconds to cache Shiny's rendered UI page in Rust, or
#'   `NULL` (the default) for no caching. Only use it when `ui` doesn't depend
#'   on the request (a `ui` written as `function(req)` usually does). Applies to
#'   apps started after the call.
#'
#' @return The names of the rebound functions, invisibly.
#' @examples
#' \dontrun{
#' doorbell::mask_shiny()
#' shiny::runApp("my-app")
#' }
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
    if (
      !is.numeric(cache_page) ||
        length(cache_page) != 1 ||
        is.na(cache_page) ||
        cache_page <= 0
    ) {
      stop("`cache_page` must be a positive number of seconds.", call. = FALSE)
    }
    # Applies to apps Shiny starts from now on; see front_routes().
    .doorbell$front_extra <- list(front_route("GET", "/", cache = cache_page))
  }
  mask_httpuv(pkg)
}

#' @rdname mask_fiery
#' @export
mask_ambiorix <- function() {
  # ambiorix calls httpuv as `httpuv::fn()`, so httpuv itself is masked.
  require_framework("ambiorix")
  mask_httpuv("httpuv")
}

require_framework <- function(pkg) {
  if (!requireNamespace(pkg, quietly = TRUE)) {
    stop("Package '", pkg, "' is not installed.", call. = FALSE)
  }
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
