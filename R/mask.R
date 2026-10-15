#' Run a package that imports httpuv on httprs
#'
#' `mask_httpuv()` rebinds the httpuv functions that `pkg` imports (such as
#' `startServer()` and `service()`) to their httprs equivalents, so the
#' package's servers run on httprs without code changes. `unmask_httpuv()`
#' restores the originals. Servers already running are not affected.
#'
#' This is experimental and meant for trying httprs with existing frameworks;
#' it changes another package's namespace at runtime. It only covers functions
#' `pkg` imports: calls written as `httpuv::fn()` are not redirected.
#'
#' @param pkg Name of a loaded package that imports from httpuv.
#' @return The names of the rebound functions, invisibly.
#' @examples
#' \dontrun{
#' mask_httpuv("fiery")
#' app <- fiery::Fire$new()
#' app$ignite() # now served by httprs
#' unmask_httpuv("fiery")
#' }
#' @export
mask_httpuv <- function(pkg) {
  imports <- parent.env(asNamespace(pkg))
  masked <- .httprs$masked[[pkg]]
  if (is.null(masked)) {
    masked <- list()
  }
  ours <- getNamespaceExports("httprs")
  for (name in ls(imports, all.names = TRUE)) {
    original <- get(name, envir = imports)
    if (!is.function(original) || !identical(environmentName(environment(original)), "httpuv")) {
      next
    }
    if (!name %in% ours) {
      next
    }
    if (is.null(masked[[name]])) {
      masked[[name]] <- original
    }
    rebind(imports, name, getExportedValue("httprs", name))
  }
  .httprs$masked[[pkg]] <- masked
  invisible(names(masked))
}

#' @rdname mask_httpuv
#' @export
unmask_httpuv <- function(pkg) {
  masked <- .httprs$masked[[pkg]]
  if (is.null(masked)) {
    return(invisible(character()))
  }
  imports <- parent.env(asNamespace(pkg))
  for (name in names(masked)) {
    rebind(imports, name, masked[[name]])
  }
  .httprs$masked[[pkg]] <- NULL
  invisible(names(masked))
}

#' Run a web framework on httprs
#'
#' Convenience wrappers around [mask_httpuv()] for the frameworks httprs has
#' been tested with. Call one before starting the app. plumber2 runs on fiery,
#' so `mask_plumber2()` masks fiery.
#'
#' @return The names of the rebound functions, invisibly.
#' @examples
#' \dontrun{
#' httprs::mask_shiny()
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
mask_shiny <- function() {
  mask_httpuv(require_framework("shiny"))
}

#' @rdname mask_fiery
#' @export
mask_ambiorix <- function() {
  mask_httpuv(require_framework("ambiorix"))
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
