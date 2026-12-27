#' @section Options:
#' Set these before you start a server.
#'
#' * `doorbell.max_body_bytes`: the largest request body or WebSocket message to
#'   accept, in bytes. doorbell rejects a larger body with status 413. `0` and
#'   the default, `Inf`, mean no limit.
#' * `doorbell.gzip`: compress responses? Default: `TRUE`.
#' * `doorbell.cache_max_bytes`: memory for each cached route, in bytes.
#'   Default: 64 MB.
#'
#' doorbell reads these environment variables when you start the first server:
#'
#' * `DOORBELL_THREADS`: how many threads serve connections. Default: one per
#'   core, up to 4.
#' * `DOORBELL_SPIN_US`: how many microseconds R polls for the next request
#'   before it sleeps. Use `0` for the least CPU. Default: 200.
#'
#' @keywords internal
#' @useDynLib doorbell, .registration = TRUE
#' @import rlang
#' @importFrom R6 R6Class
"_PACKAGE"

# Maps ids of servers, WebSockets and streams to the R code that serves them.
.doorbell <- new.env(parent = emptyenv())
.doorbell$servers <- list()
.doorbell$pending <- new.env(parent = emptyenv())
.doorbell$ws <- new.env(parent = emptyenv())
.doorbell$streams <- new.env(parent = emptyenv())
.doorbell$chunks <- new.env(parent = emptyenv())
.doorbell$readers <- new.env(parent = emptyenv())
# Events that an interrupt left.
.doorbell$batch <- NULL
.doorbell$next_id <- 0L
.doorbell$is_armed <- FALSE
.doorbell$paused <- FALSE
.doorbell$version <- NULL
.doorbell$all <- list()
.doorbell$masked <- list()
.doorbell$pages <- NULL
