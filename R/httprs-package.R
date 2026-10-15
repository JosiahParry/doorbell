#' @section Options:
#' Set these before starting a server.
#'
#' * `httprs.max_body_bytes`: the largest request body accepted, in bytes.
#'   Larger requests get a 413 response, before the body is read when the
#'   client declares its size. Default: no limit.
#' * `httprs.gzip`: compress responses for clients that accept gzip.
#'   Default: `TRUE`.
#' * `httprs.cache_max_bytes`: memory each cached route may use for
#'   responses. Default: 64 MB.
#'
#' Environment variables, read when the first server starts:
#'
#' * `HTTPRS_THREADS`: Rust worker threads. Default: the number of cores,
#'   up to 4.
#' * `HTTPRS_SPIN_US`: how long R spins waiting for the next request before
#'   sleeping, in microseconds, while serving. Spinning saves the cost of
#'   waking R (about 12 microseconds) when requests or messages arrive in quick
#'   succession; set 0 to use the least CPU. Default: 200.
#'
#' @keywords internal
#' @useDynLib httprs, .registration = TRUE
#' @importFrom R6 R6Class
"_PACKAGE"

# Session-wide state. Rust owns all I/O; this only maps server and
# WebSocket ids back to the R handlers that serve them.
.httprs <- new.env(parent = emptyenv())
.httprs$servers <- list()
.httprs$pending <- new.env(parent = emptyenv())
.httprs$ws <- new.env(parent = emptyenv())
.httprs$streams <- new.env(parent = emptyenv())
.httprs$next_id <- 0L
.httprs$cancel_doorbell <- NULL
.httprs$paused <- FALSE
.httprs$version <- NULL
.httprs$all <- list()
.httprs$masked <- list()
.httprs$front_extra <- NULL

httprs_version <- function() {
  if (is.null(.httprs$version)) {
    .httprs$version <- utils::packageVersion("httprs")
  }
  .httprs$version
}
