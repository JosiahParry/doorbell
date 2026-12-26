# Turns requests into the Rook environments that httpuv apps expect, and runs
# the app's handlers.

# A Rook input stream over the request body. The body stays in Rust until
# the app first reads it.
body_stream <- function(req) {
  data <- NULL
  pos <- 0L
  bytes <- function() {
    if (is.null(data)) {
      data <<- req$body()
    }
    data
  }
  self <- new.env(parent = emptyenv())
  self$read <- function(l = -1L) {
    d <- bytes()
    n <- length(d)
    end <- if (l < 0) n else min(n, pos + l)
    if (end <= pos) {
      return(raw())
    }
    out <- d[(pos + 1L):end]
    pos <<- end
    out
  }
  self$read_lines <- function(n = -1L) {
    d <- bytes()
    if (pos >= length(d)) {
      return(character())
    }
    rest <- d[(pos + 1L):length(d)]
    newlines <- which(rest == as.raw(10L))
    cut <- if (n >= 0 && length(newlines) >= n) {
      if (n == 0) 0L else newlines[n]
    } else {
      length(rest)
    }
    pos <<- pos + cut
    if (cut == 0) {
      return(character())
    }
    con <- rawConnection(rest[seq_len(cut)])
    on.exit(close(con))
    readLines(con, warn = FALSE, skipNul = TRUE)
  }
  self$rewind <- function() {
    pos <<- 0L
    invisible()
  }
  self$close <- function() invisible()
  class(self) <- "doorbell_input_stream"
  self
}

null_stream <- local({
  self <- new.env(parent = emptyenv())
  self$read <- function(l = -1L) raw()
  self$read_lines <- function(n = -1L) character()
  self$rewind <- function() invisible()
  self$close <- function() invisible()
  class(self) <- "doorbell_input_stream"
  self
})

error_stream <- local({
  self <- new.env(parent = emptyenv())
  self$cat <- function(..., sep = " ", fill = FALSE, labels = NULL) {
    base::cat(..., sep = sep, fill = fill, labels = labels, file = stderr())
  }
  self$flush <- function() base::flush(stderr())
  class(self) <- "doorbell_error_stream"
  self
})

rook_env <- function(req) {
  r <- .Call(wrap__HttpRequest__rook_vars, req)
  env <- list2env(as.vector(r$vars, "list"), parent = emptyenv())
  env$HEADERS <- r$headers
  env$rook.input <- if (r$has_body) body_stream(req) else null_stream
  env$rook.errors <- error_stream
  # Reading the version is slow, so do it once.
  .doorbell$version <- .doorbell$version %||% utils::packageVersion("doorbell")
  env$httpuv.version <- .doorbell$version
  # For send_stream().
  env$doorbell.request <- req
  env
}

error_response <- function(e) {
  e <- as_condition(e)
  list(
    status = 500L,
    headers = list("Content-Type" = "text/plain; charset=UTF-8"),
    body = paste("ERROR:", conditionMessage(e), collapse = "\n")
  )
}

not_found <- list(
  status = 404L,
  headers = list("Content-Type" = "text/plain"),
  body = "404 Not Found\n"
)

empty_response <- list(status = 500L, body = "Application returned no response")

# Send `resp`. A malformed one is an error.
respond_now <- function(req, resp) {
  if (length(resp) == 0) {
    resp <- empty_response
  }
  .Call(wrap__HttpRequest__respond, req, resp)
  invisible()
}

# Send `resp`, whatever it is, without ever throwing.
send_response <- function(req, resp) {
  tryCatch(
    respond_now(req, resp),
    error = function(e) req$respond(error_response(e))
  )
  invisible()
}

# Send what an app returned, which may be a promise.
answer <- function(req, resp) {
  if (!is.object(resp)) {
    respond_now(req, resp)
  } else if (inherits(resp, c("doorbell_stream", "doorbell_events"))) {
    start_stream(req, resp)
  } else if (promises::is.promising(resp)) {
    promises::then(
      resp,
      onFulfilled = function(value) send_response(req, value),
      onRejected = function(e) send_response(req, error_response(e))
    )
  } else {
    respond_now(req, resp)
  }
  invisible()
}

take_pending <- function(id) {
  env <- .doorbell$pending[[id]]
  if (!is.null(env)) {
    rm(list = id, envir = .doorbell$pending)
  }
  env
}

# Look up an app component the way httpuv apps are written: lists are read
# once, environments (R6, reference classes) on every call so the app can
# swap handlers while running.
app_member <- function(app, name) {
  value <- tryCatch(app[[name]], error = function(e) NULL)
  if (is.null(value)) {
    value <- tryCatch(do.call("$", list(app, name)), error = function(e) NULL)
  }
  value
}

app_handler <- function(app, name) {
  f <- app_member(app, name)
  if (!is.function(f)) {
    return(NULL)
  }
  if (is.environment(app)) {
    function(...) app_member(app, name)(...)
  } else {
    f
  }
}

# Build the event handlers for an httpuv-style app.
rook_handlers <- function(app) {
  if (is.function(app)) {
    app <- list(call = app)
  }
  call <- app_handler(app, "call")
  on_headers <- app_handler(app, "onHeaders")
  on_ws_open <- app_handler(app, "onWSOpen")

  list(
    has_headers = !is.null(on_headers),
    has_ws = !is.null(on_ws_open),

    request = function(req) {
      env <- if (!is.null(on_headers)) take_pending(req$id())
      if (is.null(env)) {
        env <- rook_env(req)
      } else {
        # The body arrived after onHeaders saw this environment.
        env$rook.input <- body_stream(req)
      }
      if (is.null(call)) {
        send_response(req, not_found)
      } else {
        answer(req, call(env))
      }
    },

    # A request without a body: onHeaders, then call, in one trip.
    full = function(req) {
      env <- rook_env(req)
      resp <- on_headers(env)
      if (!is.null(resp)) {
        send_response(req, resp)
      } else if (is.null(call)) {
        send_response(req, not_found)
      } else {
        answer(req, call(env))
      }
    },

    headers = function(req) {
      env <- rook_env(req)
      resp <- on_headers(env)
      if (is.null(resp)) {
        id <- req$id()
        assign(id, env, envir = .doorbell$pending)
        if (!req$proceed()) take_pending(id)
      } else {
        send_response(req, resp)
      }
    },

    ws_open = on_ws_open
  )
}
