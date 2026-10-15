#' Route requests to R functions
#'
#' Build an app as a set of routes, then [serve()] it. Routes are matched in
#' Rust before R sees the request: unmatched paths get 404, wrong methods get
#' 405 with an `Allow` header, and [fixed_response()] routes are answered
#' without R at all.
#'
#' Paths use `{name}` for a parameter and `{*name}` for the rest of the path,
#' e.g. `"/users/{id}"` or `"/files/{*path}"`. A route matches `HEAD`
#' requests too if it matches `GET`.
#'
#' A handler is `function(req)` or `function(req, params)`, where `params`
#' is a named list of the path parameters. It returns one of:
#'
#' * a string: `200` with `text/plain`;
#' * a raw vector: `200` with `application/octet-stream`;
#' * an [http_response()];
#' * a promise of any of these.
#'
#' @param router A router.
#' @param method An HTTP method, e.g. `"GET"`.
#' @param path The path pattern.
#' @param handler A function, a [fixed_response()], or an [sse_channel()].
#' @return The router, so calls can be piped.
#' @examples
#' app <- router() |>
#'   route("GET", "/", function(req) "Hello") |>
#'   route("GET", "/users/{id}", function(req, params) {
#'     paste("user", params$id)
#'   }) |>
#'   route("GET", "/health", fixed_response("ok"))
#' @export
router <- function() {
  structure(
    list(routes = list(), fallback = NULL, static = list()),
    class = "httprs_router"
  )
}

#' @rdname router
#' @export
route <- function(router, method, path, handler) {
  check_router(router)
  if (!is.function(handler) && !inherits(handler, c("httprs_fixed", "SseChannel"))) {
    stop(
      "`handler` must be a function, a fixed_response(), or an sse_channel().",
      call. = FALSE
    )
  }
  router$routes[[length(router$routes) + 1L]] <- list(
    method = toupper(method),
    path = path,
    handler = handler
  )
  router
}

#' @rdname router
#' @param dir A directory to serve under `path`; see [staticPath()].
#' @param ... Passed to [staticPath()].
#' @export
route_static <- function(router, path, dir, ...) {
  check_router(router)
  router$static[[path]] <- staticPath(dir, ...)
  router
}

#' @rdname router
#' @export
route_fallback <- function(router, handler) {
  check_router(router)
  if (!is.function(handler)) {
    stop("`handler` must be a function.", call. = FALSE)
  }
  router$fallback <- handler
  router
}

check_router <- function(x) {
  if (!inherits(x, "httprs_router")) {
    stop("Expected a router(); got ", class(x)[1], ".", call. = FALSE)
  }
}

#' Responses
#'
#' `http_response()` describes a response from a route handler.
#' `fixed_response()` describes a response known in advance: routed to with
#' [route()], it is served from memory by Rust and never reaches R.
#'
#' @param body A string, a raw vector, or `NULL`.
#' @param status The HTTP status code.
#' @param headers A named list of headers.
#' @param type The `Content-Type`. Defaults to `text/plain` for strings and
#'   `application/octet-stream` for raw vectors.
#' @export
http_response <- function(body = NULL, status = 200L, headers = list(), type = NULL) {
  if (!is.null(type)) {
    headers[["Content-Type"]] <- type
  }
  list(status = status, headers = headers, body = body)
}

#' @rdname http_response
#' @export
fixed_response <- function(body, status = 200L, type = NULL) {
  if (is.character(body)) {
    body <- charToRaw(enc2utf8(paste(body, collapse = "\n")))
    if (is.null(type)) type <- "text/plain; charset=UTF-8"
  } else if (!is.raw(body)) {
    stop("`body` must be a string or a raw vector.", call. = FALSE)
  }
  if (is.null(type)) {
    type <- "application/octet-stream"
  }
  structure(
    list(body = body, status = as.integer(status), type = type),
    class = "httprs_fixed"
  )
}

# Compile a router: fixed routes go to Rust, functions get an index into
# the handler list that route events carry.
compile_router <- function(router) {
  table <- HttpRouter$new()
  fns <- list()
  for (r in router$routes) {
    h <- r$handler
    if (inherits(h, "httprs_fixed")) {
      table$fixed(r$method, r$path, h$status, h$type, h$body)
    } else if (inherits(h, "SseChannel")) {
      table$channel(r$method, r$path, h)
    } else {
      fns[[length(fns) + 1L]] <- h
      table$handler(r$method, r$path, length(fns))
    }
  }
  if (!is.null(router$fallback)) {
    fns[[length(fns) + 1L]] <- router$fallback
    table$fallback(length(fns))
  }
  takes_params <- vapply(
    fns,
    function(f) {
      args <- names(formals(f))
      length(args) >= 2 || "..." %in% args
    },
    logical(1)
  )

  handlers <- list(
    route = function(id, req, params) {
      if (takes_params[[id]]) {
        answer(req, fns[[id]], req, params)
      } else {
        answer(req, fns[[id]], req)
      }
    }
  )
  list(table = table, handlers = handlers)
}

#' Serve a router
#'
#' @param router A [router()].
#' @param host,port Address to listen on. Port `0` picks a free port.
#' @param block Keep serving until interrupted? If `FALSE`, return the
#'   server, which then serves whenever R is idle or [service()] runs.
#' @return A server object, invisibly when `block` is `FALSE`.
#' @export
serve <- function(router, host = "127.0.0.1", port = 8080L, block = !interactive()) {
  check_router(router)
  server <- RouterServer$new(router, host, port)
  if (!block) {
    return(invisible(server))
  }
  on.exit(server$stop())
  service(0)
}

#' Router server
#'
#' A server running a [router()]. Create with [serve()].
#'
#' @keywords internal
#' @export
RouterServer <- R6Class(
  "RouterServer",
  cloneable = FALSE,
  inherit = Server,
  public = list(
    #' @description Start a server.
    #' @param router A [router()].
    #' @param host,port Address to listen on.
    initialize = function(router, host, port) {
      private$host <- host
      compiled <- compile_router(router)
      private$launch_handlers(
        compiled$handlers,
        normalizeStaticPaths(router$static),
        staticPathOptions(),
        function(id, handlers, paths, opts) {
          HttpServer$start_tcp(
            id,
            host,
            as.integer(port),
            FALSE,
            FALSE,
            use_gzip(),
            paths,
            opts,
            compiled$table
          )
        }
      )
      private$port <- private$handle$port()
    },
    #' @description The host the server is bound to.
    getHost = function() private$host,
    #' @description The port the server is bound to.
    getPort = function() private$port
  ),
  private = list(host = NULL, port = NULL)
)
