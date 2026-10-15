# How events get from Rust to R
#
# Every server pushes events (requests, WebSocket traffic) onto one channel
# in Rust. R takes them in batches in two ways:
#
# * Idle console: a doorbell socket becomes readable when events are
#   waiting, and `later::later_fd()` runs `drain()`.
# * Busy serving (`service()`, `runServer()`): R blocks inside
#   `poll_events()` until the next event arrives, with no wake-up cost.

batch_size <- 256L

register_server <- function(handlers) {
  .doorbell$next_id <- .doorbell$next_id + 1L
  id <- .doorbell$next_id
  .doorbell$servers[[as.character(id)]] <- handlers
  id
}

deregister_server <- function(id) {
  .doorbell$servers[[as.character(id)]] <- NULL
  if (length(.doorbell$servers) == 0) {
    disarm_doorbell()
  }
}

arm_doorbell <- function() {
  if (!is.null(.doorbell$cancel_doorbell) || length(.doorbell$servers) == 0) {
    return(invisible())
  }
  .doorbell$cancel_doorbell <- later::later_fd(
    function(ready) {
      .doorbell$cancel_doorbell <- NULL
      # Handlers must schedule their own work (later::later(), promises)
      # on the global loop, not on doorbell's private doorbell loop.
      later::with_loop(later::global_loop(), drain())
      arm_doorbell()
    },
    readfds = doorbell_fd(),
    loop = doorbell_loop()
  )
  invisible()
}

# The doorbell waits on a child of the global loop: it still runs whenever
# the global loop does, but an idle server doesn't make
# `later::loop_empty()` FALSE.
doorbell_loop <- function() {
  if (is.null(.doorbell$loop)) {
    .doorbell$loop <- later::create_loop(parent = later::global_loop())
  }
  .doorbell$loop
}

disarm_doorbell <- function() {
  cancel <- .doorbell$cancel_doorbell
  .doorbell$cancel_doorbell <- NULL
  if (is.function(cancel)) {
    cancel()
  }
  invisible()
}

drain <- function(timeout = 0) {
  dispatch_events(poll_events(timeout, batch_size))
}

# How each kind of event reaches its server's handlers. `poll_events()`
# groups a batch by kind, in this order.
event_handlers <- list(
  headers = function(h, ev) h$headers(ev$req),
  full = function(h, ev) h$full(ev$req),
  request = function(h, ev) h$request(ev$req),
  route = function(h, ev) h$route(ev$route, ev$req, ev$params),
  ws_open = function(h, ev) h$ws_open(ev$conn, ev$handle, ev$req),
  ws_message = function(h, ev) h$ws_message(ev$conn, ev$binary, ev$data),
  ws_close = function(h, ev) h$ws_close(ev$conn)
)

dispatch_events <- function(batch) {
  if (is.null(batch)) {
    return(0L)
  }
  n <- 0L
  for (kind in names(batch)) {
    events <- batch[[kind]]
    if (kind == "stream_close") {
      # Streams are tracked session-wide, so this works after a server stops.
      for (ev in events) {
        close_stream(ev$stream)
      }
      n <- n + length(events)
    } else if (length(events) > 0) {
      dispatch_kind(event_handlers[[kind]], events)
      n <- n + length(events)
    }
  }
  n
}

# One tryCatch per kind, not per event: after an error, resume with the
# next event.
dispatch_kind <- function(handle, events) {
  n <- length(events)
  i <- 0L
  while (i < n) {
    tryCatch(
      while (i < n) {
        i <- i + 1L
        ev <- events[[i]]
        h <- .doorbell$servers[[as.character(ev$server)]]
        if (is.null(h)) {
          if (!is.null(ev$req)) {
            ev$req$respond(list(status = 503L, body = "Server stopped"))
          }
        } else {
          handle(h, ev)
        }
      },
      error = function(e) {
        message("doorbell: error while dispatching: ", conditionMessage(e))
      }
    )
  }
  invisible()
}

# Run due later callbacks, wait up to `timeout` seconds for server events,
# and dispatch them.
step <- function(timeout) {
  later::run_now(0, all = FALSE)
  wait <- min(timeout, later::next_op_secs())
  n <- drain(max(wait, 0))
  later::run_now(0, all = FALSE)
  n
}

#' Process requests
#'
#' Handle pending HTTP requests, WebSocket messages, and [later::later()]
#' callbacks. When the R console is idle this happens on its own; call
#' `service()` when R is busy running code.
#'
#' Unlike httpuv, `service()` waits on doorbell's event channel directly, so
#' while it runs requests are handed to R without going through the later
#' event loop.
#'
#' @param timeoutMs Approximate number of milliseconds to wait before
#'   returning. If 0 or `Inf`, keep processing until [interrupt()] is
#'   called. If `NA`, process whatever is pending without waiting.
#' @return `TRUE`, invisibly.
#' @export
service <- function(timeoutMs = ifelse(interactive(), 100, 1000)) {
  if (is.na(timeoutMs)) {
    step(0)
  } else if (timeoutMs == 0 || is.infinite(timeoutMs)) {
    .doorbell$paused <- FALSE
    slice <- if (interactive()) 0.1 else 1
    while (!.doorbell$paused) {
      step(slice)
    }
  } else {
    step(timeoutMs / 1000)
  }
  invisible(TRUE)
}

#' Interrupt the service loop
#'
#' Makes a running [runServer()] or `service(0)` return to its caller.
#'
#' @export
interrupt <- function() {
  .doorbell$paused <- TRUE
  invisible()
}
