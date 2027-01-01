#' Start an app from a `_server.yml` file
#'
#' You don't have to call `launch_server()` on a hosting platform that supports
#' `_server.yml`.
#'
#' ```yaml
#' engine: doorbell
#' constructor: app.R
#' options:
#'   host: 0.0.0.0
#'   port: 8000
#' ```
#'
#' `constructor` is an R file next to `_server.yml` that ends with a [router()]
#' or a call to [serve()]. Write its paths relative to that folder. `options` are
#' optional, and replace the arguments of [serve()].
#'
#' @param settings String. The path to `_server.yml`.
#' @param host,port The address and port to listen on. They replace the ones in
#'   `_server.yml`, unless they are `NULL`.
#' @param ... Ignored.
#' @return `NULL`, invisibly, after the server stops.
#' @export
launch_server <- function(settings, host = NULL, port = NULL, ...) {
  check_string(settings)
  check_installed("yaml")
  config <- yaml::read_yaml(settings)
  file <- config$constructor
  if (!is_string(file)) {
    cli::cli_abort(
      "{.file {settings}} needs a {.field constructor}, such as {.val app.R}."
    )
  }
  # Paths in the app start from its folder.
  folder <- setwd(dirname(settings))
  # doorbell reads the comments above routes.
  local_options(keep.source = TRUE)
  launch$active <- TRUE
  launch$host <- host %||% config$options$host
  launch$port <- port %||% config$options$port
  on.exit({
    setwd(folder)
    rm(list = names(launch), envir = launch)
  })
  app <- source(file, local = new_environment(parent = global_env()))$value
  if (!inherits(app, "RouterServer")) {
    serve(app)
  }
  invisible()
}

# The host and port for serve() while launch_server() runs, so that an app that
# calls serve() needs no change.
launch <- new_environment()
