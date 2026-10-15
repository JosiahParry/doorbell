#' Server class
#'
#' Parent class of [WebServer] and [PipeServer].
#'
#' @keywords internal
#' @export
Server <- R6Class(
  "Server",
  cloneable = FALSE,
  public = list(
    #' @description Stop the server and close all its connections.
    stop = function() {
      if (!private$running) {
        return(invisible())
      }
      private$running <- FALSE
      private$handle$stop()
      deregister_server(private$id)
      .doorbell$all <- Filter(function(s) !identical(s, self), .doorbell$all)
      invisible()
    },
    #' @description Is the server running?
    isRunning = function() private$running,
    #' @description Static paths served directly from Rust.
    getStaticPaths = function() {
      if (!private$running) {
        return(NULL)
      }
      private$static_paths
    },
    #' @description Add or replace static paths.
    #' @param ... Named paths: a directory or a [staticPath()].
    #' @param .list A named list of the same.
    setStaticPath = function(..., .list = NULL) {
      if (!private$running) {
        return(invisible())
      }
      paths <- normalizeStaticPaths(c(list(...), .list))
      private$handle$set_static_paths(paths)
      private$static_paths[names(paths)] <- paths
      invisible()
    },
    #' @description Remove a static path.
    #' @param path The URL path to remove.
    removeStaticPath = function(path) {
      if (!private$running) {
        return(invisible())
      }
      path <- as.character(path)
      private$handle$remove_static_paths(path)
      private$static_paths[path] <- NULL
      invisible()
    },
    #' @description Default options for static paths.
    getStaticPathOptions = function() {
      if (!private$running) {
        return(NULL)
      }
      private$static_options
    },
    #' @description Change default options for static paths.
    #' @param ... Named options; see [staticPathOptions()].
    #' @param .list A named list of the same.
    setStaticPathOption = function(..., .list = NULL) {
      if (!private$running) {
        return(invisible())
      }
      opts <- c(list(...), .list)
      if (any_unnamed(opts)) {
        stop("All items must be named.")
      }
      opts <- opts[unique(names(opts))]
      unknown <- setdiff(names(opts), names(formals(staticPathOptions)))
      if (length(unknown)) {
        stop("Unknown options: ", paste(unknown, collapse = ", "))
      }
      opts <- normalizeStaticPathOptions(opts)
      private$handle$set_static_options(opts)
      for (name in names(opts)) {
        if (!is.null(opts[[name]])) {
          private$static_options[[name]] <- opts[[name]]
        }
      }
      invisible()
    }
  ),
  private = list(
    id = NULL,
    handle = NULL,
    running = FALSE,
    static_paths = list(),
    static_options = NULL,

    launch = function(app, start) {
      handlers <- rook_handlers(app)
      private$static_paths <- normalizeStaticPaths(app_member(
        app,
        "staticPaths"
      ))
      opts <- app_member(app, "staticPathOptions")
      if (is.null(opts)) {
        opts <- staticPathOptions()
      } else if (!inherits(opts, "staticPathOptions")) {
        stop("staticPathOptions must be an object of class staticPathOptions.")
      }
      private$launch_handlers(
        handlers,
        private$static_paths,
        normalizeStaticPathOptions(opts),
        start
      )
    },

    # Register `handlers` and start serving via `start()`, which receives
    # the server id, handlers, static paths and static options.
    launch_handlers = function(handlers, static_paths, static_options, start) {
      private$static_paths <- static_paths
      private$static_options <- static_options
      private$id <- register_server(handlers)
      private$handle <- tryCatch(
        start(
          private$id,
          handlers,
          private$static_paths,
          private$static_options
        ),
        error = function(e) {
          deregister_server(private$id)
          stop(conditionMessage(e), call. = FALSE)
        }
      )
      private$running <- TRUE
      .doorbell$all <- c(.doorbell$all, self)
      arm_doorbell()
    }
  )
)

#' Web server
#'
#' A server listening on a TCP port. Create with [startServer()].
#'
#' @keywords internal
#' @export
WebServer <- R6Class(
  "WebServer",
  cloneable = FALSE,
  inherit = Server,
  public = list(
    #' @description Start a server.
    #' @param host,port Address to listen on.
    #' @param app An httpuv-style app; see [startServer()].
    #' @param quiet Ignored; errors are always raised.
    initialize = function(host, port, app, quiet = FALSE) {
      private$host <- host
      private$launch(app, function(id, handlers, paths, opts) {
        HttpServer$start_tcp(
          id,
          host,
          as.integer(port),
          handlers$has_headers,
          handlers$has_ws,
          use_gzip(),
          paths,
          opts,
          build_front_router(front_routes(app)),
          TRUE,
          max_body_bytes()
        )
      })
      private$port <- private$handle$port()
    },
    #' @description The host the server is bound to.
    getHost = function() private$host,
    #' @description The port the server is bound to.
    getPort = function() private$port
  ),
  private = list(host = NULL, port = NULL)
)

#' Pipe server
#'
#' A server listening on a Unix domain socket or Windows named pipe. Create with
#' [startPipeServer()].
#'
#' @keywords internal
#' @export
PipeServer <- R6Class(
  "PipeServer",
  cloneable = FALSE,
  inherit = Server,
  public = list(
    #' @description Start a server.
    #' @param name Path of the socket, or name of the named pipe.
    #' @param mask Optional umask applied while creating the socket.
    #' @param app An httpuv-style app; see [startServer()].
    #' @param quiet Ignored.
    initialize = function(name, mask, app, quiet = FALSE) {
      if (is.null(mask)) {
        mask <- -1L
      }
      private$mask <- mask
      private$launch(app, function(id, handlers, paths, opts) {
        HttpServer$start_pipe(
          id,
          name,
          as.integer(mask),
          handlers$has_headers,
          handlers$has_ws,
          use_gzip(),
          paths,
          opts,
          build_front_router(front_routes(app)),
          TRUE,
          max_body_bytes()
        )
      })
      private$name <- normalizePath(name)
    },
    #' @description The socket path.
    getName = function() private$name,
    #' @description The umask used.
    getMask = function() private$mask
  ),
  private = list(name = NULL, mask = NULL)
)

use_gzip <- function() isTRUE(getOption("doorbell.gzip", TRUE))

max_body_bytes <- function() as.numeric(getOption("doorbell.max_body_bytes", Inf))

#' Create an HTTP/WebSocket server
#'
#' Starts serving `app` in the background and returns immediately. A drop-in
#' replacement for [httpuv::startServer()]: `app` is a list (or environment)
#' with any of `call`, `onHeaders`, `onWSOpen`, `staticPaths`, and
#' `staticPathOptions`, following the
#' [Rook](https://github.com/jeffreyhorner/Rook) conventions.
#'
#' `call(req)` returns `list(status, headers, body)` or a promise of one.
#' `body` can be a string, a raw vector, `NULL`, or `list(file = path,
#' owned = FALSE)` to stream a file (deleted afterwards if `owned`).
#'
#' Requests are processed whenever R is idle, or while [service()] runs.
#'
#' @param host Address to listen on, e.g. `"127.0.0.1"` or `"0.0.0.0"`.
#' @param port Port to listen on; `0` picks a free port (see `$getPort()`).
#' @param app The application.
#' @param quiet Kept for compatibility; failures always raise an error.
#' @return A [WebServer] object.
#' @export
startServer <- function(host, port, app, quiet = FALSE) {
  WebServer$new(host, port, app, quiet)
}

#' @rdname startServer
#' @param name Path of the Unix domain socket, or on Windows the name of the
#'   named pipe, such as `"\\\\.\\pipe\\myapp"`.
#' @param mask If non-negative, the umask used while creating the socket.
#'   Ignored on Windows.
#' @export
startPipeServer <- function(name, mask, app, quiet = FALSE) {
  PipeServer$new(name, mask, app, quiet)
}

#' @rdname startServer
#' @export
startDaemonizedServer <- startServer

#' Stop servers
#'
#' @param server A server returned by [startServer()].
#' @export
stopServer <- function(server) {
  if (!inherits(server, "Server")) {
    stop("Object must be an object of class Server.")
  }
  server$stop()
}

#' @rdname stopServer
#' @export
stopDaemonizedServer <- stopServer

#' @rdname stopServer
#' @export
stopAllServers <- function() {
  for (s in .doorbell$all) {
    s$stop()
  }
  invisible()
}

#' @rdname stopServer
#' @export
listServers <- function() {
  .doorbell$all
}

#' Run a server until interrupted
#'
#' @inheritParams startServer
#' @param interruptIntervalMs Ignored; kept for compatibility.
#' @export
runServer <- function(host, port, app, interruptIntervalMs = NULL) {
  server <- startServer(host, port, app)
  on.exit(stopServer(server))
  service(0)
}
