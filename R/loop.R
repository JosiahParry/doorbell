# How events get from 'Rust' to R
#
# Every server pushes its events onto one channel in 'Rust'. R gets them in
# batches in two ways:
#
# * Idle console: a socket becomes readable when events are waiting, and
#   later::later_fd() runs drain().
# * Inside service(): R waits in poll_events() for the next event.

batch_size <- 256L

# Never call the function that later_fd() returns. After a cancel, 'later' frees an
# R object on another thread, which damages R's memory. The wait stays instead, and
# the next server uses it.
arm_doorbell <- function() {
  # After the last server stops, its connections still have to run their close
  # callbacks, and promises from `next_chunk()` still have to reject.
  is_quiet <- length(.doorbell$servers) == 0 &&
    length(.doorbell$ws) == 0 &&
    length(.doorbell$streams) == 0 &&
    length(.doorbell$chunks) == 0 &&
    length(.doorbell$readers) == 0
  if (.doorbell$is_armed || is_quiet) {
    return(invisible())
  }
  # A child of the global loop runs whenever the global loop does, but an idle
  # server doesn't make later::loop_empty() FALSE.
  if (is.null(.doorbell$loop)) {
    .doorbell$loop <- later::create_loop(parent = later::global_loop())
  }
  later::later_fd(
    function(ready) {
      # Without a new wait, an idle console would never see a request again. So an
      # interrupt can end only drain().
      suspendInterrupts({
        .doorbell$is_armed <- FALSE
        tryCatch(
          # Handlers schedule their own work on the global loop, not on this one.
          allowInterrupts(later::with_loop(later::global_loop(), drain())),
          finally = arm_doorbell()
        )
      })
    },
    readfds = doorbell_fd(),
    loop = .doorbell$loop
  )
  .doorbell$is_armed <- TRUE
  invisible()
}

# These don't need the server, so they work after it stops.
session_handlers <- list(
  dropped = function(ev) take_pending(ev$id),

  ws_open = function(ev) {
    server <- .doorbell$servers[[as.character(ev$server)]]
    if (is.null(server)) {
      ev$handle$close(1001L, "Server stopped")
      return()
    }
    route <- if (ev$route > 0) server$routes[[ev$route]]
    request <- if (is.null(route)) {
      take_pending(ev$req$id()) %||% rook_env(ev$req)
    } else {
      route$request(ev$req, ev$params)
    }
    ws <- WebSocket$new(ev$handle, request)
    assign(ev$conn, ws, envir = .doorbell$ws)
    is_open <- FALSE
    # Also after an interrupt.
    on.exit(if (!is_open) ws$close(1011L, "Error in onWSOpen"))
    tryCatch(
      {
        if (is.null(route)) {
          server$ws_open(ws)
        } else {
          route$open(ws)
        }
        is_open <- TRUE
      },
      error = function(e) {
        message("doorbell: error in WebSocket handler: ", conditionMessage(e))
      }
    )
  },

  ws_message = function(ev) {
    ws <- .doorbell$ws[[ev$conn]]
    tryCatch(
      for (callback in ws$messageCallbacks) {
        callback(ev$binary, ev$data)
      },
      error = function(e) {
        message("Error in onWSMessage: ", conditionMessage(e))
        ws$close(1011L, "Error executing onWSMessage")
      }
    )
  },

  ws_close = function(ev) {
    ws <- .doorbell$ws[[ev$conn]]
    if (is.null(ws)) {
      return()
    }
    rm(list = ev$conn, envir = .doorbell$ws)
    ws$handle <- NULL
    for (callback in ws$closeCallbacks) {
      try(callback())
    }
  },

  # `stream$send()` can continue.
  stream_room = function(ev) {
    stream <- .doorbell$streams[[ev$stream]]
    if (!is.null(stream$room)) {
      suspendInterrupts({
        stream$room <- NULL
        stream$resolve(NULL)
      })
    }
  },

  stream_close = function(ev) {
    stream <- .doorbell$streams[[ev$stream]]
    if (is.null(stream)) {
      return()
    }
    rm(list = ev$stream, envir = .doorbell$streams)
    if (!is.null(stream$room)) {
      stream$reject(stream_closed)
    }
    for (callback in stream$callbacks) {
      try(callback())
    }
  },

  # The answer to `next_chunk()`.
  chunk = function(ev) {
    suspendInterrupts({
      waiting <- .doorbell$chunks[[ev$id]]
      rm(list = ev$id, envir = .doorbell$chunks)
      if (ev$failed) {
        waiting$reject(simpleError(
          "The request ended before its whole body arrived."
        ))
      } else {
        waiting$resolve(ev$data)
      }
    })
  },

  incoming = function(ev) {
    reader <- .doorbell$readers[[ev$reader]]
    if (!is.null(reader)) {
      read_batch(reader, reader$ptr$take(batch_size), 0L)
    }
  },

  reader_problem = function(ev) {
    if (!is.null(.doorbell$readers[[ev$reader]])) {
      message("doorbell: ", ev$text)
      if (ev$is_over) {
        rm(list = ev$reader, envir = .doorbell$readers)
      }
    }
  }
)

# poll_events() groups a batch by type. Requests have one element per request in
# each field, and other types are lists of events.
drain <- function(timeout = 0) {
  # What an interrupt left comes first.
  batch <- .doorbell$batch
  n <- 0L
  # The requests that R works on, and the current one.
  reqs <- list()
  i <- 0L
  is_done <- FALSE
  # Runs no handlers, so that a second interrupt can't end them halfway.
  on.exit(
    if (!is_done) {
      suspendInterrupts({
        if (i > 0) {
          reqs[[i]]$respond(interrupted)
        }
        if (i < length(reqs)) {
          left <- lapply(events, `[`, seq_along(reqs) > i)
          batch <- c(set_names(list(left), type), batch)
        }
        # A handler can call service(), whose events arrived after these.
        .doorbell$batch <- c(batch, .doorbell$batch)
        later::later(\() drain())
      })
    }
  )
  if (is.null(batch)) {
    # Otherwise an interrupt can lose the events that 'Rust' hands over.
    suspendInterrupts(batch <- poll_events(timeout, batch_size))
  } else {
    .doorbell$batch <- NULL
  }
  for (type in names(batch)) {
    events <- batch[[type]]
    batch[[type]] <- NULL
    if (type %in% names(session_handlers)) {
      n <- n + length(events)
      each_event(
        events,
        session_handlers[[type]],
        keep = \(rest) batch <<- c(set_names(list(rest), type), batch)
      )
    } else {
      reqs <- events$req
      i <- 0L
      n <- n + length(reqs)
      servers <- events$server
      if (type == "route") {
        # `events` has one element per request in each field. One tryCatch() for
        # all of them, where an error becomes that request's response.
        route_ids <- events$route
        server <- 0L
        handler <- NULL
        while (i < length(reqs)) {
          tryCatch(
            while (i < length(reqs)) {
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
      } else {
        # For httpuv-style apps. `type` is the name of the app's handler.
        each_event(
          reqs,
          function(req) {
            i <<- i + 1L
            server <- .doorbell$servers[[as.character(servers[[i]])]]
            if (is.null(server)) {
              send_response(req, server_stopped)
            } else {
              server[[type]](req)
            }
          },
          function(req, error) send_response(req, error_response(error))
        )
      }
      reqs <- list()
      i <- 0L
    }
  }
  is_done <- TRUE
  n
}

interrupted <- list(status = 503L, body = "503 Service Unavailable\n")

server_stopped <- list(status = 503L, body = "503 Service Unavailable\n")

# One tryCatch per type, not per event: after an error, resume with the next.
# After an interrupt, `keep` receives the events that are left.
each_event <- function(
  events,
  handle,
  recover = function(event, error) {
    message("doorbell: error while dispatching: ", conditionMessage(error))
  },
  keep = \(rest) NULL
) {
  n <- length(events)
  i <- 0L
  on.exit(if (i < n) suspendInterrupts(keep(events[(i + 1L):n])))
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
#' `service()` processes waiting requests and WebSocket messages, and runs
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
      # An error in a later() callback must not end the server.
      tryCatch(
        while (!.doorbell$paused) {
          step(longest_wait)
        },
        error = function(e) {
          message("doorbell: error in a callback: ", conditionMessage(e))
        }
      )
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
