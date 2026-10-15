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
.httprs$sse <- new.env(parent = emptyenv())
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
