#' Server-sent events
#'
#' Return `sse(setup)` from a handler to answer with an event stream.
#' `setup(stream)` runs once the response headers are sent, and sends events
#' with `stream$send(data, event = NULL, id = NULL, retry = NULL)` whenever
#' it likes. Sending never blocks: schedule work with [later::later()],
#' promises, or `coro::async()` functions, which all run on R's event loop.
#'
#' The stream stays open until `stream$close()` is called, the client
#' disconnects, or, if `setup` returns a promise (as `coro::async()`
#' functions do), that promise settles. Functions registered with
#' `stream$on_close()` run in every case. Rust sends keep-alive comments
#' while the stream is idle.
#'
#' A reconnecting client sends the id of the last event it saw, available
#' as `req$header("last-event-id")`.
#'
#' @param setup A function of one argument, the stream.
#' @return An object to return from a handler.
#' @seealso [sse_channel()] to send the same events to many clients.
#' @examples
#' app <- router() |>
#'   route("GET", "/ticks", function(req) {
#'     sse(function(stream) {
#'       n <- 0
#'       tick <- function() {
#'         if (!stream$is_open()) return()
#'         n <<- n + 1
#'         stream$send(n, event = "tick", id = n)
#'         later::later(tick, 1)
#'       }
#'       tick()
#'     })
#'   })
#' @export
sse <- function(setup) {
  if (!is.function(setup)) {
    stop("`setup` must be a function.", call. = FALSE)
  }
  structure(list(setup = setup), class = "httprs_sse")
}

#' Broadcast event streams
#'
#' A channel that any number of clients subscribe to. Route to it with
#' [route()]: subscribing happens in Rust and never involves R. Calling
#' `channel$publish(data, event = NULL, id = NULL)` formats the event once and
#' Rust sends it to every subscriber, so publishing costs the same for one
#' client or ten thousand. `channel$subscribers()` counts connected clients.
#'
#' A client that falls more than `capacity` events behind skips ahead and is
#' sent a comment saying how many it missed.
#'
#' @param capacity How many events a slow client may fall behind.
#' @examples
#' news <- sse_channel()
#' app <- router() |> route("GET", "/news", news)
#' # later, from anywhere in the session:
#' news$publish("{\"headline\": \"hello\"}", event = "news")
#' @export
sse_channel <- function(capacity = 256L) {
  SseChannel$new(as.integer(capacity))
}

#' Server-sent events in existing frameworks
#'
#' `sse_upgrade()` answers the current request with an event stream from
#' inside any framework running on httprs (see [mask_fiery()],
#' [mask_plumber2()]). `request` is a Rook environment or anything holding one
#' as `$origin`, such as a reqres request in fiery and plumber2. `setup` works
#' as in [sse()]. Whatever response the framework sends afterwards is ignored.
#'
#' `sse_handler()` turns `function(stream, ...)` into a plumber2 handler that
#' does this. The function is called with the stream plus any of plumber2's
#' handler arguments it names (`request`, `query`, path parameters, ...).
#'
#' With httprs loaded, plumber2 annotation files can also use the `@sse` tag:
#'
#' ```
#' #* @get /ticks
#' #* @sse
#' function(stream) {
#'   stream$send("hello")
#' }
#' ```
#'
#' @param request The framework's request object.
#' @param setup A function of one argument, the stream.
#' @param handler A function whose first argument is the stream.
#' @return `sse_upgrade()` returns `TRUE`, invisibly. `sse_handler()` returns a
#'   plumber2 handler.
#' @export
sse_upgrade <- function(request, setup) {
  req <- httprs_request(request)
  if (is.null(req)) {
    stop(
      "Server-sent events need the app to run on httprs. ",
      "Call mask_fiery() or mask_plumber2() before starting it.",
      call. = FALSE
    )
  }
  start_sse(req, setup)
  invisible(TRUE)
}

#' @rdname sse_upgrade
#' @export
sse_handler <- function(handler) {
  force(handler)
  user_formals <- formals(handler)[-1]
  wanted <- setdiff(names(user_formals), "...")
  takes_dots <- "..." %in% names(user_formals)
  # plumber2 only passes the arguments a handler names, so the wrapper names
  # the same ones as `handler`.
  wrapper <- function() {
    env <- environment()
    named <- setdiff(names(formals(sys.function())), "...")
    present <- named[!vapply(
      named,
      function(nm) do.call(missing, list(as.name(nm)), envir = env),
      logical(1)
    )]
    args <- mget(present, envir = env)
    pass <- args[names(args) %in% wanted]
    if (takes_dots) {
      pass <- c(pass, list(...))
    }
    sse_upgrade(args$request, function(stream) {
      do.call(handler, c(list(stream), pass))
    })
    getExportedValue("plumber2", "Break")
  }
  formals(wrapper) <- c(
    alist(request = ),
    user_formals[setdiff(wanted, "request")],
    alist(... = )
  )
  wrapper
}

# The httprs request behind a framework's request object.
httprs_request <- function(x) {
  if (inherits(x, "HttpRequest")) {
    return(x)
  }
  if (is.environment(x) && exists("httprs.request", envir = x, inherits = FALSE)) {
    return(get("httprs.request", envir = x))
  }
  origin <- tryCatch(x$origin, error = function(e) NULL)
  if (is.environment(origin) && exists("httprs.request", envir = origin, inherits = FALSE)) {
    return(get("httprs.request", envir = origin))
  }
  NULL
}

register_plumber2_tag <- function(...) {
  add_tag <- getExportedValue("plumber2", "add_plumber2_tag")
  add_tag("sse", function(block, call, tags, values, env) {
    block$handler <- sse_handler(block$handler)
    block
  })
}

start_sse <- function(req, setup) {
  stream <- req$start_sse()
  if (!stream$is_open()) {
    return(invisible())
  }
  assign(stream$id(), stream, envir = .httprs$sse)
  result <- tryCatch(setup(stream), error = function(e) {
    message("httprs: error in sse() setup: ", conditionMessage(e))
    stream$close()
    NULL
  })
  if (is.object(result) && promises::is.promising(result)) {
    promises::finally(
      promises::catch(result, function(e) {
        message("httprs: error in sse() stream: ", conditionMessage(e))
      }),
      function() stream$close()
    )
  }
  invisible()
}

# Run a closed stream's on_close callbacks and forget it.
close_sse <- function(id) {
  stream <- .httprs$sse[[id]]
  if (is.null(stream)) {
    return(invisible())
  }
  rm(list = id, envir = .httprs$sse)
  for (callback in stream$close_callbacks()) {
    try(callback())
  }
  invisible()
}
