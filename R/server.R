#' Server classes
#'
#' Create a `WebServer` with [startServer()], and a `PipeServer` with
#' [startPipeServer()]. Both inherit from `Server`.
#'
#' @return A server object.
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
      # R clears the pointer before it runs R finalizers at exit.
      tryCatch(private$handle$stop(), error = function(e) NULL)
      .doorbell$servers[[as.character(private$id)]] <- NULL
      .doorbell$all <- Filter(function(s) !identical(s, self), .doorbell$all)
      invisible()
    },
    #' @description Check whether the server is running.
    isRunning = function() private$running,
    #' @description List the static paths.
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
    #' @description Get the default options for static paths.
    getStaticPathOptions = function() {
      if (!private$running) {
        return(NULL)
      }
      private$static_options
    },
    #' @description Change default options for static paths.
    #' @param ... Named options. See [staticPathOptions()].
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
      if (is.function(app)) {
        app <- list(call = app)
      }
      call <- app_handler(app, "call")
      on_headers <- app_handler(app, "onHeaders")
      on_ws_open <- app_handler(app, "onWSOpen")

      handlers <- list(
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
    # the server id, handlers, static paths, and static options.
    launch_handlers = function(handlers, static_paths, static_options, start) {
      private$static_paths <- static_paths
      private$static_options <- static_options
      .doorbell$next_id <- .doorbell$next_id + 1L
      private$id <- .doorbell$next_id
      .doorbell$servers[[as.character(private$id)]] <- handlers
      private$handle <- tryCatch(
        start(
          private$id,
          handlers,
          private$static_paths,
          private$static_options
        ),
        error = function(e) {
          .doorbell$servers[[as.character(private$id)]] <- NULL
          stop(conditionMessage(e), call. = FALSE)
        }
      )
      private$running <- TRUE
      .doorbell$all <- c(.doorbell$all, self)
      arm_doorbell()
    }
  )
)

#' @rdname Server
#' @export
WebServer <- R6Class(
  "WebServer",
  cloneable = FALSE,
  inherit = Server,
  public = list(
    #' @description Start a server.
    #' @param host,port Address to listen on.
    #' @param app An app. See [startServer()].
    #' @param quiet Not used.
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
          build_front_router(app),
          TRUE,
          max_body_bytes(),
          NULL
        )
      })
      private$port <- private$handle$port()
    },
    #' @description Get the address.
    getHost = function() private$host,
    #' @description Get the port.
    getPort = function() private$port
  ),
  private = list(host = NULL, port = NULL)
)

#' @rdname Server
#' @export
PipeServer <- R6Class(
  "PipeServer",
  cloneable = FALSE,
  inherit = Server,
  public = list(
    #' @description Start a server.
    #' @param name Path of the socket, or name of the named pipe.
    #' @param mask The umask for creating the socket, or `NULL`.
    #' @param app An app. See [startServer()].
    #' @param quiet Not used.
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
          build_front_router(app),
          TRUE,
          max_body_bytes(),
          NULL
        )
      })
      private$name <- normalizePath(name)
    },
    #' @description Get the socket path.
    getName = function() private$name,
    #' @description Get the umask.
    getMask = function() private$mask
  ),
  private = list(name = NULL, mask = NULL)
)

use_gzip <- function() isTRUE(getOption("doorbell.gzip", TRUE))

max_body_bytes <- function() {
  as.numeric(getOption("doorbell.max_body_bytes", Inf))
}

#' Start an 'httpuv' app
#'
#' Use `startServer()` and `startPipeServer()` in place of the 'httpuv' functions
#' with the same names. For a new app, use [router()] and [serve()].
#'
#' `app` is a list or environment with any of these elements:
#'
#' * `call(req)`: a function. Return `list(status, headers, body)`, or a promise of
#'   one. `body` is a string, a raw vector, `NULL`, or `list(file = path)`. Add
#'   `owned = TRUE` to delete the file after sending it.
#' * `onHeaders(req)`: a function to call before the body of the request is read.
#'   Return `NULL` to go on to `call`, or a response.
#' * `onWSOpen(ws)`: a function of a [WebSocket].
#' * `staticPaths` and `staticPathOptions`: see [staticPath()].
#'
#' `req` is a [Rook](https://github.com/jeffreyhorner/Rook) environment.
#'
#' @param host String. Address to listen on, such as `"127.0.0.1"`.
#' @param port Integer. Port to listen on, or `0` for any free port.
#' @param app List or environment. The application.
#' @param quiet Not used. A failure is always an error.
#' @return A [WebServer] or [PipeServer].
#' @seealso [service()], [stopServer()], [mask_httpuv()]
#' @examples
#' server <- startServer("127.0.0.1", 0, list(
#'   call = function(req) {
#'     list(status = 200L, headers = list(), body = req$PATH_INFO)
#'   }
#' ))
#' server$getPort()
#' server$stop()
#' @export
startServer <- function(host, port, app, quiet = FALSE) {
  WebServer$new(host, port, app, quiet)
}

#' @rdname startServer
#' @param name String. Path of the Unix domain socket, or name of the Windows
#'   named pipe, such as `"\\\\.\\pipe\\myapp"`.
#' @param mask Integer. The umask for creating the socket, or `NULL`. Ignored on
#'   Windows.
#' @export
startPipeServer <- function(name, mask, app, quiet = FALSE) {
  PipeServer$new(name, mask, app, quiet)
}

#' @rdname startServer
#' @export
startDaemonizedServer <- startServer

#' Stop and list servers
#'
#' Use `stopServer()` to close a server and its connections, `stopAllServers()` to
#' close every server, and `listServers()` to list them.
#'
#' @param server A server from [startServer()] or [serve()].
#' @return A list of running servers for `listServers()`, and `NULL`, invisibly, for
#'   the others.
#' @examples
#' server <- router() |> serve(port = 0, block = FALSE)
#' length(listServers())
#' stopServer(server)
#' stopAllServers()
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

#' Run an 'httpuv' app until you interrupt R
#'
#' @inheritParams startServer
#' @param interruptIntervalMs Not used.
#' @return `NULL`, invisibly, after [interrupt()].
#' @examples
#' if (interactive()) {
#'   runServer("127.0.0.1", 8080, list(
#'     call = function(req) list(status = 200L, headers = list(), body = "hi")
#'   ))
#' }
#' @export
runServer <- function(host, port, app, interruptIntervalMs = NULL) {
  server <- startServer(host, port, app)
  on.exit(stopServer(server))
  service(0)
}
