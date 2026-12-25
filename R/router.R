#' Create a router
#'
#' Add routes with [route()], then start the app with [serve()].
#' 'Rust' matches each request to a route, and calls R only for routes with a
#' function handler.
#'
#' @return A router.
#' @seealso [route()], [mount()], [add_middleware()], [serve()]
#' @examples
#' router() |>
#'   route_get("/", "Hello") |>
#'   route_get("/users/{id}", \(id) paste("user", id))
#' @export
router <- function() {
  structure(
    list(
      routes = list(),
      static = list(),
      fallback = NULL,
      on_error = NULL,
      middleware = list(),
      cors = NULL
    ),
    class = "doorbell_router"
  )
}

#' Add a route
#'
#' `route_get()`, `route_post()`, `route_put()`, `route_patch()` and
#' `route_delete()` call `route()` with that method.
#'
#' # Paths
#'
#' `{name}` matches one path segment and `{*name}` matches the rest of the path,
#' as in `"/users/{id}"` and `"/files/{*path}"`.
#' An unknown path gets a 404 response and a known path with another method
#' gets a 405 response. Neither calls R.
#' A `GET` route also answers `HEAD` requests.
#'
#' # Handlers
#'
#' A function handler receives the arguments it names:
#'
#' * a path parameter, as a string
#' * `query`, the query string as a named list
#' * `body`, the request body as [read_body()] decodes it
#' * `params`, every path parameter as a named list
#' * `req`, the [request]
#'
#' [as_response()] converts the return value: text stays text, a data frame or
#' list becomes JSON, and 'htmltools' tags become HTML.
#' Use [respond()] to set the status and headers. A handler can also return a
#' promise, a [stream_response()] or a [stream_events()].
#'
#' Any other handler is a fixed response. doorbell converts it once and never
#' calls R for that route.
#'
#' # Caching
#'
#' `cache` keeps successful `GET` responses in memory for that many seconds,
#' one per path, query string and `Accept` header. If many clients ask at once,
#' R runs the handler once.
#'
#' doorbell doesn't cache a response that sets a cookie, varies by any header
#' except `Accept`, or has a `Cache-Control` of `no-store`, `no-cache` or
#' `private`.
#' Requests with an `Authorization` header skip the cache. Don't cache a
#' handler that reads cookies.
#'
#' @param router A [router()].
#' @param method Character vector. HTTP methods, such as `"GET"`.
#' @param path String. A path that starts with `/`.
#' @param handler A function, an [event_channel()], or a fixed response.
#' @param cache Number. Seconds to cache responses, or `NULL`.
#' @return The router, with the route added.
#' @examples
#' app <- router() |>
#'   route_get("/health", "ok") |>
#'   route_get("/users/{id}", \(id) list(id = id)) |>
#'   route_get("/search", \(query) paste("Results for", query$q)) |>
#'   route_post("/users", \(body) respond_json(body, status = 201L)) |>
#'   route_get("/cars", \() mtcars, cache = 60)
#' app
#' @export
route <- function(router, method, path, handler, cache = NULL) {
  add_route(router, method, path, handler, cache)
}

#' @rdname route
#' @export
route_get <- function(router, path, handler, cache = NULL) {
  add_route(router, "GET", path, handler, cache)
}

#' @rdname route
#' @export
route_post <- function(router, path, handler) {
  add_route(router, "POST", path, handler)
}

#' @rdname route
#' @export
route_put <- function(router, path, handler) {
  add_route(router, "PUT", path, handler)
}

#' @rdname route
#' @export
route_patch <- function(router, path, handler) {
  add_route(router, "PATCH", path, handler)
}

#' @rdname route
#' @export
route_delete <- function(router, path, handler) {
  add_route(router, "DELETE", path, handler)
}

add_route <- function(
  router,
  method,
  path,
  handler,
  cache = NULL,
  call = caller_env()
) {
  check_router(router, call = call)
  check_character(method, call = call)
  check_path(path, call = call)
  check_pattern(path)
  if (missing(handler)) {
    cli::cli_abort("{.arg handler} is missing.", call = call)
  }
  type <- if (is.function(handler)) {
    "handler"
  } else if (inherits(handler, "SseChannel")) {
    "channel"
  } else {
    "fixed"
  }
  if (type == "handler") {
    handler <- bind_handler(handler, path, call = call)
  } else if (type == "fixed") {
    handler <- as_response(handler)
    if (!inherits(handler, "doorbell_response")) {
      cli::cli_abort(
        "Return a stream or promise from a function.",
        call = call
      )
    }
  }
  if (!is.null(cache)) {
    check_seconds(cache, call = call)
    if (type != "handler") {
      cli::cli_abort("{.arg cache} needs a function handler.", call = call)
    }
    if (!all(toupper(method) == "GET")) {
      cli::cli_abort("{.arg cache} needs a {.val GET} route.", call = call)
    }
  }
  for (verb in toupper(method)) {
    router$routes[[length(router$routes) + 1L]] <- list(
      type = type,
      method = verb,
      path = path,
      handler = handler,
      cache = cache,
      middleware = list(),
      on_error = NULL
    )
  }
  router
}

#' Accept WebSocket connections
#'
#' doorbell calls `handler` once per connection, with the arguments it names:
#' `ws`, a [WebSocket], and those a [route()] handler can name except `body`.
#'
#' Browsers let any site open a WebSocket to your server and send your cookies
#' with it. Set `origins` if a handler trusts a cookie.
#'
#' @inheritParams route
#' @param handler Function. Registers callbacks on `ws`.
#' @param origins Character vector. Sites whose pages may connect, such as
#'   `"https://example.com"`, or `"*"` for any. doorbell sends the others a 403
#'   response, and always accepts clients that aren't browsers.
#' @return The router, with the route added.
#' @examples
#' router() |>
#'   route_websocket("/rooms/{room}", function(ws, room) {
#'     ws$send(paste("Welcome to", room))
#'     ws$onMessage(function(binary, message) ws$send(message))
#'   })
#' @export
route_websocket <- function(router, path, handler, origins = "*") {
  check_router(router)
  check_origins(origins)
  check_path(path)
  check_pattern(path)
  check_function(handler)
  router$routes[[length(router$routes) + 1L]] <- list(
    type = "socket",
    method = "WS",
    path = path,
    handler = bind_handler(handler, path, c("ws", "req", "params", "query")),
    origins = origins,
    cache = NULL,
    middleware = list(),
    on_error = NULL
  )
  router
}

#' Serve a directory of files
#'
#' 'Rust' reads and sends the files, so doorbell serves them while R is busy.
#' If no file matches, doorbell tries the other routes.
#'
#' doorbell serves every file in `dir`, including hidden files such as
#' `.Renviron` and the targets of symbolic links. Use a directory that contains
#' only public files.
#'
#' @inheritParams route
#' @param path String. The path where the files start, such as `"/assets"`.
#' @param dir String. The directory.
#' @param ... Options for [staticPath()], such as `headers`.
#' @return The router, with the directory added.
#' @examples
#' site <- system.file("example-static-site", package = "doorbell")
#' router() |> route_static("/", site)
#' @export
route_static <- function(router, path, dir, ...) {
  check_router(router)
  check_path(path)
  check_string(dir)
  options <- list(...)
  if (is.null(options$fallthrough)) {
    options$fallthrough <- TRUE
  }
  router$static[[path]] <- inject(staticPath(dir, !!!options))
  router
}

#' Handle unmatched requests and errors
#'
#' `route_fallback()` answers requests whose path matches no route.
#'
#' `route_error()` turns an error in a handler into a response. Without it,
#' doorbell logs the error and sends a plain 500 response that doesn't include
#' the message.
#'
#' @inheritParams route
#' @param handler Function. A `route_fallback()` handler can name the arguments
#'   a [route()] handler can. A `route_error()` handler receives the error
#'   condition and the [request].
#' @return The router, with the handler added.
#' @seealso [abort_request()] to stop with a status code.
#' @examples
#' router() |>
#'   route_get("/fail", \() stop("no database")) |>
#'   route_fallback(\(req) respond(paste("No page at", req$path()), 404L)) |>
#'   route_error(\(error, req) {
#'     respond_json(list(error = "Something broke"), status = 500L)
#'   })
#' @export
route_fallback <- function(router, handler) {
  check_router(router)
  check_function(handler)
  router$fallback <- bind_handler(handler, "/")
  router
}

#' @rdname route_fallback
#' @export
route_error <- function(router, handler) {
  check_router(router)
  check_accepts(handler, c("error", "req"))
  router$on_error <- handler
  router
}

#' Add one router to another
#'
#' `mount()` adds every route in `other` to `router`, with `path` in front.
#' Routes keep the middleware and error handler of `other`, and `router`'s
#' middleware wraps both.
#'
#' @inheritParams route
#' @param path String. The path to add in front, or `"/"` for none.
#' @param other A [router()].
#' @return The router, with the routes added.
#' @examples
#' users <- router() |>
#'   route_get("/", \() list("ann", "bo")) |>
#'   route_get("/{id}", \(id) list(id = id))
#'
#' router() |> mount("/users", users)
#' @export
mount <- function(router, path, other) {
  check_router(router)
  check_path(path)
  check_router(other)
  if (!is.null(other$fallback) || !is.null(other$cors)) {
    cli::cli_abort(
      "Call {.fn route_fallback} and {.fn allow_cors} on the outer router."
    )
  }
  check_middleware_applies(other)
  routes <- lapply(other$routes, function(r) {
    r$path <- join_path(path, r$path)
    r$middleware <- c(other$middleware, r$middleware)
    r$on_error <- r$on_error %||% other$on_error
    r
  })
  static <- other$static
  names(static) <- vapply(names(static), \(p) join_path(path, p), "")
  router$routes <- c(router$routes, routes)
  router$static[names(static)] <- static
  router
}

join_path <- function(prefix, path) {
  prefix <- sub("/+$", "", prefix)
  if (nzchar(prefix) && path == "/") prefix else paste0(prefix, path)
}

#' Run code around every handler
#'
#' Middleware wraps the function handlers in a router, whether you add them
#' before or after it. doorbell calls middleware in the order you add it.
#'
#' Call `forward()` to run the handler and get its response, or return another
#' response to skip the handler. `forward()` returns the error response after an
#' error, and a promise when the handler returns a promise. [set_header()] and
#' [set_cookie()] accept both.
#'
#' Fixed responses go through middleware too. doorbell sends cached responses,
#' static files, event channels and WebSocket connections without calling
#' middleware, so [serve()] refuses a router that has both. Put those routes in
#' their own router and [mount()] them.
#'
#' @inheritParams route
#' @param middleware Function. Receives the [request] and `forward`.
#' @return The router, with the middleware added.
#' @examples
#' check_token <- function(req, forward) {
#'   if (!identical(req$header("authorization"), "Bearer secret")) {
#'     return(respond("Unauthorized", 401L))
#'   }
#'   forward() |> set_header("Cache-Control", "no-store")
#' }
#'
#' private <- router() |>
#'   add_middleware(check_token) |>
#'   route_get("/report", \() mtcars)
#'
#' router() |>
#'   route_get("/health", "ok") |>
#'   mount("/private", private)
#' @export
add_middleware <- function(router, middleware) {
  check_router(router)
  check_accepts(middleware, c("req", "forward"))
  router$middleware <- c(router$middleware, middleware)
  router
}

#' Allow requests from other sites
#'
#' Adds cross-origin resource sharing (CORS) headers to every response, and
#' answers `OPTIONS` requests without calling R.
#'
#' @inheritParams route
#' @param origins Character vector. Allowed origins, such as
#'   `"https://example.com"`, or `"*"` for any.
#' @param methods,headers Character vector. Allowed methods and request
#'   headers, or `"*"` for any.
#' @param expose Character vector. Response headers that scripts may read.
#' @param credentials Bool. Allow cookies? Needs explicit `origins` and `expose`.
#' @param max_age Number. Seconds a browser may keep a preflight response.
#' @return The router, with the rules added.
#' @examples
#' router() |>
#'   route_get("/cars", \() mtcars) |>
#'   allow_cors("https://example.com")
#' @export
allow_cors <- function(
  router,
  origins = "*",
  methods = "*",
  headers = "*",
  expose = character(),
  credentials = FALSE,
  max_age = 600
) {
  check_router(router)
  check_origins(origins)
  check_character(methods)
  check_character(headers)
  check_character(expose)
  check_bool(credentials)
  check_number_decimal(max_age, min = 0)
  if (credentials && "*" %in% origins) {
    cli::cli_abort("{.arg credentials} needs explicit {.arg origins}.")
  }
  if (credentials && "*" %in% expose) {
    cli::cli_abort("{.arg credentials} needs explicit {.arg expose} headers.")
  }
  router$cors <- list(
    origins = origins,
    methods = toupper(methods),
    headers = headers,
    expose = expose,
    credentials = credentials,
    max_age = as.numeric(max_age)
  )
  router
}

#' @export
print.doorbell_router <- function(x, ...) {
  routes <- vapply(
    x$routes,
    function(r) {
      note <- switch(
        r$type,
        fixed = "fixed response",
        channel = "event channel",
        handler = if (!is.null(r$cache)) format_cache(r$cache),
      )
      paste0(
        formatC(r$method, width = -7),
        r$path,
        if (!is.null(note)) paste0("  # ", note)
      )
    },
    ""
  )
  static <- vapply(
    names(x$static),
    \(p) paste0("FILES  ", p, "  # ", x$static[[p]]$path),
    ""
  )
  cat("<router>\n")
  cat(paste0("  ", c(routes, static), "\n", recycle0 = TRUE), sep = "")
  invisible(x)
}

check_router <- function(x, arg = caller_arg(x), call = caller_env()) {
  if (!inherits(x, "doorbell_router")) {
    stop_input_type(x, "a router", arg = arg, call = call)
  }
}

check_path <- function(x, arg = caller_arg(x), call = caller_env()) {
  check_string(x, arg = arg, call = call)
  if (!startsWith(x, "/")) {
    cli::cli_abort("{.arg {arg}} must start with {.val /}.", call = call)
  }
}

format_cache <- function(seconds) {
  if (is.infinite(seconds)) "cached" else paste0("cached for ", seconds, "s")
}

# Other frameworks write `:id` and `*`, which are ordinary text here.
check_pattern <- function(path) {
  if (grepl("/(:|\\*)", path)) {
    cli::cli_warn(c(
      "The path {.val {path}} matches only that exact text.",
      i = "Write {.val {{id}}} for a parameter and {.val {{*rest}}} for the
           rest of the path."
    ))
  }
}

check_origins <- function(x, arg = caller_arg(x), call = caller_env()) {
  check_character(x, arg = arg, call = call)
  ok <- x %in% c("*", "null") | grepl("^[a-z][a-z0-9+.-]*://[^/]+$", x)
  if (!all(ok)) {
    cli::cli_abort(
      c(
        "{.arg {arg}} can't contain {.val {x[!ok]}}.",
        i = "Write a scheme and host, such as {.val https://example.com}."
      ),
      call = call
    )
  }
}

check_accepts <- function(
  x,
  wanted,
  arg = caller_arg(x),
  call = caller_env()
) {
  check_function(x, arg = arg, call = call)
  accepted <- names(formals(args(x)))
  if (length(accepted) < length(wanted) && !"..." %in% accepted) {
    cli::cli_abort(
      "{.arg {arg}} must accept {length(wanted)} arguments: {.arg {wanted}}.",
      call = call
    )
  }
}

check_seconds <- function(x, arg = caller_arg(x), call = caller_env()) {
  check_number_decimal(x, arg = arg, call = call)
  if (x <= 0) {
    cli::cli_abort("{.arg {arg}} must be positive.", call = call)
  }
}

# Middleware may check credentials, so nothing may answer in front of it.
check_middleware_applies <- function(router, call = caller_env()) {
  skips <- function(r) {
    has_middleware <- length(router$middleware) + length(r$middleware) > 0
    has_middleware &&
      (r$type %in% c("channel", "socket") || !is.null(r$cache))
  }
  paths <- c(
    vapply(Filter(skips, router$routes), `[[`, "", "path"),
    if (length(router$middleware) > 0) names(router$static)
  )
  if (length(paths) > 0) {
    cli::cli_abort(
      c(
        "Middleware can't run for {.val {paths}}.",
        i = "Cached routes, files, event channels and WebSockets skip it.",
        i = "Put {cli::qty(paths)}{?it/them} in a separate router and
             {.fn mount} it beside this one."
      ),
      call = call
    )
  }
}

# Give 'Rust' the route table. Handlers get a number, which each event returns.
compile_router <- function(router, call = caller_env()) {
  check_middleware_applies(router, call = call)
  answers_options <- vapply(router$routes, \(r) r$method == "OPTIONS", NA)
  if (!is.null(router$cors) && any(answers_options)) {
    cli::cli_abort(
      "{.fn allow_cors} answers every {.val OPTIONS} request, so a route can't.",
      call = call
    )
  }
  table <- HttpRouter$new()
  handlers <- list()
  add_handler <- function(r) {
    run <- if (r$type == "socket") {
      r$handler
    } else {
      compile_handler(
        r$handler,
        c(router$middleware, r$middleware),
        r$on_error %||% router$on_error
      )
    }
    handlers[[length(handlers) + 1L]] <<- run
    length(handlers)
  }
  max_bytes <- getOption("doorbell.cache_max_bytes", 64 * 1024^2)
  for (r in router$routes) {
    wrapped <- length(router$middleware) + length(r$middleware) > 0
    if (r$type == "fixed" && wrapped) {
      r$type <- "handler"
      r$handler <- local({
        response <- r$handler
        function(req, params) response
      })
    }
    switch(
      r$type,
      fixed = table$fixed(r$method, r$path, unclass(r$handler)),
      channel = table$channel(r$method, r$path, r$handler),
      socket = table$socket(r$path, add_handler(r), r$origins),
      handler = table$handler(
        r$method,
        r$path,
        add_handler(r),
        r$cache %||% 0,
        max_bytes
      )
    )
  }
  if (!is.null(router$fallback)) {
    table$fallback(add_handler(list(
      type = "handler",
      handler = router$fallback
    )))
  }
  list(table = table, handlers = handlers)
}
