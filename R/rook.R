# Rook adapter: turns doorbell requests into the Rook environments that
# httpuv apps expect, and runs the app's handlers.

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
    strsplit(rawToChar(rest[seq_len(cut)]), "\n", fixed = TRUE)[[1]]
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
  r <- req$rook_vars()
  env <- list2env(as.list(r$vars), envir = new.env(parent = emptyenv()))
  env$HEADERS <- r$headers
  env$rook.input <- if (r$has_body) body_stream(req) else null_stream
  env$rook.errors <- error_stream
  env$httpuv.version <- doorbell_version()
  # Lets apps reach doorbell features, e.g. sse_upgrade() from a reqres request.
  env$doorbell.request <- req
  env
}

error_response <- function(e) {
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

# Send `resp`, whatever it is, without ever throwing.
empty_response <- list(status = 500L, body = "Application returned no response")

# Send `resp`; errors (e.g. a malformed response list) propagate.
respond_now <- function(req, resp) {
  if (is.null(resp) || length(resp) == 0) {
    resp <- empty_response
  }
  req$respond(resp)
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

# Call `f(...)` and send its result, which may be a promise.
answer <- function(req, f, ...) {
  tryCatch(
    {
      resp <- f(...)
      if (inherits(resp, "doorbell_sse")) {
        run_stream(req$start_sse(), resp$setup, "sse()")
      } else if (inherits(resp, "doorbell_stream")) {
        start_stream(req, resp)
      } else if (is.object(resp) && promises::is.promising(resp)) {
        # is.object() first: a plain list is the common case, and it skips
        # the S3 lookup in is.promising().
        promises::then(
          resp,
          onFulfilled = function(value) send_response(req, value),
          onRejected = function(e) send_response(req, error_response(e))
        )
      } else {
        respond_now(req, resp)
      }
    },
    error = function(e) send_response(req, error_response(e))
  )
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
      }
      if (is.null(call)) {
        send_response(req, not_found)
      } else {
        answer(req, call, env)
      }
    },

    # A bodyless request: onHeaders, then call, in one dispatch.
    full = function(req) {
      env <- rook_env(req)
      resp <- tryCatch(on_headers(env), error = error_response)
      if (!is.null(resp)) {
        send_response(req, resp)
      } else if (is.null(call)) {
        send_response(req, not_found)
      } else {
        answer(req, call, env)
      }
    },

    headers = function(req) {
      env <- rook_env(req)
      resp <- tryCatch(on_headers(env), error = error_response)
      if (is.null(resp)) {
        assign(
          req$id(),
          env,
          envir = .doorbell$pending
        )
        if (!req$proceed()) take_pending(req$id())
      } else {
        send_response(req, resp)
      }
    },

    ws_open = function(conn, handle, req) {
      env <- take_pending(req$id())
      if (is.null(env)) {
        env <- rook_env(req)
      }
      ws <- WebSocket$new(handle, env)
      assign(conn, ws, envir = .doorbell$ws)
      result <- try(on_ws_open(ws))
      if (inherits(result, "try-error")) {
        ws$close(1011L, "Error in onWSOpen")
      }
    },

    ws_message = function(conn, binary, data) {
      ws <- .doorbell$ws[[conn]]
      if (is.null(ws)) {
        return(invisible())
      }
      # One tryCatch around all callbacks: this runs for every message.
      tryCatch(
        for (handler in ws$messageCallbacks) {
          handler(binary, data)
        },
        error = function(e) {
          message("Error in onWSMessage: ", conditionMessage(e))
          ws$close(1011L, "Error executing onWSMessage")
        }
      )
      invisible()
    },

    ws_close = function(conn) {
      key <- conn
      ws <- .doorbell$ws[[key]]
      if (is.null(ws)) {
        return(invisible())
      }
      rm(list = key, envir = .doorbell$ws)
      ws$handle <- NULL
      for (handler in ws$closeCallbacks) {
        try(handler())
      }
    }
  )
}
