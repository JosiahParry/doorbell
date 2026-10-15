#' @section Options:
#' Set these before starting a server.
#'
#' * `doorbell.max_body_bytes`: the largest request body accepted, in bytes.
#'   Larger requests get a 413 response, before the body is read when the
#'   client declares its size. Default: no limit.
#' * `doorbell.gzip`: compress responses for clients that accept gzip.
#'   Default: `TRUE`.
#' * `doorbell.cache_max_bytes`: memory each cached route may use for
#'   responses. Default: 64 MB.
#'
#' Environment variables, read when the first server starts:
#'
#' * `DOORBELL_THREADS`: Rust worker threads. Default: the number of cores,
#'   up to 4.
#' * `DOORBELL_SPIN_US`: how long R spins waiting for the next request before
#'   sleeping, in microseconds, while serving. Spinning saves the cost of
#'   waking R (about 12 microseconds) when requests or messages arrive in quick
#'   succession; set 0 to use the least CPU. Default: 200.
#'
#' @keywords internal
#' @useDynLib doorbell, .registration = TRUE
#' @importFrom R6 R6Class
"_PACKAGE"

# Session-wide state. Rust owns all I/O; this only maps server and
# WebSocket ids back to the R handlers that serve them.
.doorbell <- new.env(parent = emptyenv())
.doorbell$servers <- list()
.doorbell$pending <- new.env(parent = emptyenv())
.doorbell$ws <- new.env(parent = emptyenv())
.doorbell$streams <- new.env(parent = emptyenv())
.doorbell$next_id <- 0L
.doorbell$cancel_doorbell <- NULL
.doorbell$paused <- FALSE
.doorbell$version <- NULL
.doorbell$all <- list()
.doorbell$masked <- list()
.doorbell$front_extra <- NULL

doorbell_version <- function() {
  if (is.null(.doorbell$version)) {
    .doorbell$version <- utils::packageVersion("doorbell")
  }
  .doorbell$version
}
