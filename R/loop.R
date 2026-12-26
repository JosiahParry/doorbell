# How events get from 'Rust' to R
#
# Every server pushes its events onto one channel in 'Rust'. R takes them in
# batches in two ways:
#
# * Idle console: a socket becomes readable when events are waiting, and
#   later::later_fd() runs drain().
# * Inside service(): R waits in poll_events() for the next event.

batch_size <- 256L

register_server <- function(handlers) {
  .doorbell$next_id <- .doorbell$next_id + 1L
  id <- .doorbell$next_id
  .doorbell$servers[[as.character(id)]] <- handlers
  id
}

deregister_server <- function(id) {
  .doorbell$servers[[as.character(id)]] <- NULL
  if (is_quiet()) {
    disarm_doorbell()
  }
}

# After the last server stops, its connections still have to run their close
# callbacks.
is_quiet <- function() {
  length(.doorbell$servers) == 0 &&
    length(.doorbell$ws) == 0 &&
    length(.doorbell$streams) == 0
}

arm_doorbell <- function() {
  if (!is.null(.doorbell$cancel_doorbell) || is_quiet()) {
    return(invisible())
  }
  .doorbell$cancel_doorbell <- later::later_fd(
    function(ready) {
      .doorbell$cancel_doorbell <- NULL
      on.exit(arm_doorbell())
      # Handlers schedule their own work on the global loop, not on this one.
      later::with_loop(later::global_loop(), drain())
    },
    readfds = doorbell_fd(),
    loop = doorbell_loop()
  )
  invisible()
}

# A child of the global loop runs whenever the global loop does, but an idle
# server doesn't make later::loop_empty() FALSE.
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

# These don't need the server, so they work after it stops.
session_handlers <- list(
  dropped = function(ev) take_pending(ev$id),
  ws_open = function(ev) open_websocket(ev),
  ws_message = function(ev) receive_message(ev$conn, ev$binary, ev$data),
  ws_close = function(ev) close_websocket(ev$conn),
  stream_close = function(ev) close_stream(ev$stream)
)

# poll_events() groups a batch by type. Requests have one element per request in
# each field, and other types are lists of events.
dispatch_events <- function(batch) {
  n <- 0L
  # Without an interrupt this is empty when the function returns.
  on.exit(abandon_events(batch))
  for (type in names(batch)) {
    events <- batch[[type]]
    batch[[type]] <- NULL
    if (is.null(events)) {
      next
    }
    if (type %in% names(session_handlers)) {
      n <- n + length(events)
      each_event(events, session_handlers[[type]])
    } else {
      n <- n + length(events$req)
      if (type == "route") {
        run_routes(events)
      } else {
        run_app(events, type)
      }
    }
  }
  n
}

# Someone interrupted R, so nothing will handle these events.
abandon_events <- function(batch) {
  for (type in names(batch)) {
    if (type %in% c("dropped", "ws_close", "stream_close")) {
      each_event(batch[[type]], session_handlers[[type]])
    } else if (type == "ws_open") {
      each_event(batch[[type]], \(ev) ev$handle$close(1011L, "Interrupted"))
    } else if (type != "ws_message") {
      abandon_requests(batch[[type]]$req)
    }
  }
}

abandon_requests <- function(reqs) {
  each_event(reqs, \(req) req$respond(interrupted))
}

interrupted <- list(status = 503L, body = "503 Service Unavailable\n")

server_stopped <- list(status = 503L, body = "503 Service Unavailable\n")

# One tryCatch per type, not per event: after an error, resume with the next.
each_event <- function(
  events,
  handle,
  recover = function(event, error) {
    message("doorbell: error while dispatching: ", conditionMessage(error))
  }
) {
  n <- length(events)
  i <- 0L
  while (i < n) {
    tryCatch(
      while (i < n) {
        i <- i + 1L
        handle(events[[i]])
      },
      error = function(e) recover(events[[i]], e)
    )
  }
  invisible()
}

# Requests for httpuv-style apps. `type` names the app's handler.
run_app <- function(events, type) {
  i <- 0L
  done <- FALSE
  on.exit(if (!done) abandon_requests(events$req[i:length(events$req)]))
  each_event(
    events$req,
    function(req) {
      i <<- i + 1L
      server <- .doorbell$servers[[as.character(events$server[[i]])]]
      if (is.null(server)) {
        send_response(req, server_stopped)
      } else {
        server[[type]](req)
      }
    },
    function(req, error) send_response(req, error_response(error))
  )
  done <- TRUE
}

# The same loop for routes, where an error becomes that request's response.
# `events` has one element per request in each field.
run_routes <- function(events) {
  reqs <- events$req
  servers <- events$server
  route_ids <- events$route
  n <- length(reqs)
  i <- 0L
  server <- 0L
  handler <- NULL
  done <- FALSE
  on.exit(if (!done) abandon_requests(reqs[i:n]))
  while (i < n) {
    tryCatch(
      while (i < n) {
        i <- i + 1L
        req <- reqs[[i]]
        if (servers[[i]] != server) {
          server <- servers[[i]]
          key <- as.character(server)
        }
        routes <- .doorbell$servers[[key]]$routes
        if (is.null(routes)) {
          req$respond(server_stopped)
        } else {
          handler <- routes[[route_ids[[i]]]]
          params <- events$params[[i]]
          reply(req, handler$run(req, params), handler, params)
        }
      },
      error = function(e) {
        try(reply_error(reqs[[i]], e, handler, events$params[[i]]))
      }
    )
  }
  done <- TRUE
  invisible()
}

# Run due later callbacks, wait up to `timeout` seconds for server events,
# and dispatch them.
step <- function(timeout) {
  repeat {
    later::run_now(0, all = FALSE)
    wait <- max(min(timeout, later::next_op_secs(), longest_wait), 0)
    n <- drain(wait)
    if (n > 0 || wait < longest_wait) {
      break
    }
    # R can't notice Ctrl-C during the wait, but Sys.sleep() checks for it.
    Sys.sleep(0)
    timeout <- timeout - wait
  }
  later::run_now(0, all = FALSE)
  n
}

longest_wait <- 0.1

#' Process requests
#'
#' `service()` answers waiting requests, delivers WebSocket messages and runs
#' [later::later()] callbacks. R does this by itself when the console is idle.
#' Call `service()` when R is busy running your code.
#'
#' `interrupt()` makes `service(0)`, [serve()] or [runServer()] return.
#'
#' @param timeoutMs Number. Milliseconds to wait for a request. `0` or `Inf`
#'   processes requests until you call `interrupt()`, and `NA` doesn't wait.
#' @return `service()` returns `TRUE`, invisibly. `interrupt()` returns `NULL`,
#'   invisibly.
#' @examples
#' server <- router() |>
#'   route_get("/", "Hello") |>
#'   serve(port = 0, block = FALSE)
#' for (i in 1:3) {
#'   Sys.sleep(0.01)
#'   service(NA)
#' }
#' server$stop()
#' @export
service <- function(timeoutMs = ifelse(interactive(), 100, 1000)) {
  if (is.na(timeoutMs)) {
    step(0)
  } else if (timeoutMs == 0 || is.infinite(timeoutMs)) {
    .doorbell$paused <- FALSE
    while (!.doorbell$paused) {
      step(longest_wait)
    }
  } else {
    step(timeoutMs / 1000)
  }
  invisible(TRUE)
}

#' @rdname service
#' @export
interrupt <- function() {
  .doorbell$paused <- TRUE
  invisible()
}
