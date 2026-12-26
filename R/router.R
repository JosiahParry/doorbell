#' Create a router
#'
#' Add routes with [route()], then start the app with [serve()].
#' 'Rust' matches each request to a route, and calls R only for routes with a
#' function handler.
#'
#' @return A router.
#' @seealso [route()], [nest_router()], [add_state()], [serve()]
#' @examples
#' router() |>
#'   route_get("/", "Hello") |>
#'   route_get("/users/{id}", \(req) paste("user", req$params$id))
#' @export
router <- function() {
  structure(
    list(
      routes = list(),
      static = list(),
      fallback = NULL,
      state = list(),
      content_types = list(),
      on_error = NULL,
      sessions = NULL,
      cors = NULL,
      openapi = NULL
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
#' A function handler receives the arguments it names, in any order:
#'
#' * `req`, the [request], with the path parameters, the query string and the body
#' * `state`, the values from [add_state()]
#'
#' `serve()` stops with an error if a handler needs anything else.
#'
#' [as_response()] converts the return value: text stays text, a data frame or
#' list becomes JSON, and 'htmltools' tags become HTML.
#' Use [response()] to set the status, the headers, or the format. A handler can also return a
#' promise, a [stream_response()] or a [stream_events()].
#'
#' Any other handler is a fixed response. doorbell converts it once and never
#' calls R for that route.
#'
#' # Layers
#'
#' `layers` run before the handler, in order, and can name the same arguments.
#' Use them for what several routes need, such as a check that somebody is
#' signed in.
#'
#' If a layer returns `NULL`, the request continues. If it returns a
#' [response()] or calls [abort_request()], doorbell sends that and skips the
#' rest. Any other value is an error. If a layer returns a promise, doorbell
#' waits for it.
#'
#' A layer can store a value for the next layers and the handler, as in
#' `req$user <- find_user(req)`. In R an assignment returns its value, so end that
#' layer with `NULL`.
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
#' @param layers List of functions that run before `handler`.
#' @param cache Number. Seconds to cache responses, or `NULL`.
#' @param docs [describe_route()], or `FALSE` to leave the route out of what
#'   [add_openapi()] shows.
#' @return The router, with the route added.
#' @examples
#' app <- router() |>
#'   route_get("/health", "ok") |>
#'   route_get("/users/{id}", \(req) list(id = req$params$id)) |>
#'   route_get("/search", \(req) paste("Results for", req$query$q)) |>
#'   route_post("/users", \(req) response(req$body, status = 201L)) |>
#'   route_get("/cars", \() mtcars, cache = 60)
#' app
#'
#' check_token <- function(req) {
#'   if (!identical(req$header("authorization"), "Bearer secret")) {
#'     abort_request(401L)
#'   }
#' }
#' router() |>
#'   route_get("/report", \() mtcars, layers = list(check_token))
#' @export
route <- function(
  router,
  method,
  path,
  handler,
  layers = list(),
  cache = NULL,
  docs = NULL
) {
  add_route(router, method, path, handler, layers, cache, docs)
}

#' @rdname route
#' @export
route_get <- function(
  router,
  path,
  handler,
  layers = list(),
  cache = NULL,
  docs = NULL
) {
  add_route(router, "GET", path, handler, layers, cache, docs)
}

#' @rdname route
#' @export
route_post <- function(
  router,
  path,
  handler,
  layers = list(),
  docs = NULL
) {
  add_route(router, "POST", path, handler, layers, docs = docs)
}

#' @rdname route
#' @export
route_put <- function(
  router,
  path,
  handler,
  layers = list(),
  docs = NULL
) {
  add_route(router, "PUT", path, handler, layers, docs = docs)
}

#' @rdname route
#' @export
route_patch <- function(
  router,
  path,
  handler,
  layers = list(),
  docs = NULL
) {
  add_route(router, "PATCH", path, handler, layers, docs = docs)
}

#' @rdname route
#' @export
route_delete <- function(
  router,
  path,
  handler,
  layers = list(),
  docs = NULL
) {
  add_route(router, "DELETE", path, handler, layers, docs = docs)
}

add_route <- function(
  router,
  method,
  path,
  handler,
  layers = list(),
  cache = NULL,
  docs = NULL,
  call = caller_env()
) {
  check_router(router, call = call)
  check_character(method, call = call)
  check_path(path, call = call)
  check_pattern(path)
  check_path_params(path, call = call)
  if (missing(handler)) {
    cli::cli_abort("{.arg handler} is missing.", call = call)
  }
  check_layers(layers, call = call)
  check_docs(docs, call = call)
  # What the caller wrote for `handler`.
  name <- substitute(handler, call)
  type <- if (is.function(handler)) {
    "handler"
  } else if (inherits(handler, "SseChannel")) {
    "channel"
  } else {
    "fixed"
  }
  if (type == "fixed") {
    handler <- as_response(handler)
    if (!inherits(handler, "doorbell_response")) {
      cli::cli_abort(
        "Return a stream or promise from a function.",
        call = call
      )
    }
    if (!is.null(handler$session)) {
      cli::cli_abort(
        "Call {.fn set_session} and {.fn clear_session} in a function.",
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
    if (length(layers) > 0) {
      cli::cli_abort(
        c(
          "A route can't have both {.arg layers} and {.arg cache}.",
          i = "doorbell sends a cached response without calling R."
        ),
        call = call
      )
    }
  }
  for (verb in toupper(method)) {
    router$routes[[length(router$routes) + 1L]] <- list(
      type = type,
      method = verb,
      path = path,
      handler = handler,
      layers = layers,
      cache = cache,
      docs = docs,
      name = if (is.symbol(name)) as.character(name)
    )
  }
  router
}

#' Accept WebSocket connections
#'
#' doorbell calls `handler` once per connection, with the arguments it names:
#' `ws`, a [WebSocket], and those a [route()] handler can name. `layers` run
#' before the connection opens, and can refuse it.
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
#'   route_websocket("/rooms/{room}", function(ws, req) {
#'     ws$send(paste("Welcome to", req$params$room))
#'     ws$onMessage(function(binary, message) ws$send(message))
#'   })
#' @export
route_websocket <- function(
  router,
  path,
  handler,
  origins = "*",
  layers = list()
) {
  check_router(router)
  check_origins(origins)
  check_path(path)
  check_pattern(path)
  check_path_params(path)
  check_function(handler)
  check_layers(layers)
  router$routes[[length(router$routes) + 1L]] <- list(
    type = "socket",
    method = "WS",
    path = path,
    handler = handler,
    layers = layers,
    origins = origins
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
#' Browsers can show an old copy of a file for a while. To make them ask each
#' time whether it changed, use `headers = list("Cache-Control" = "no-cache")`.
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
  if (!file.exists(dir)) {
    cli::cli_abort(c(
      "Can't find directory {.path {dir}}.",
      i = "The working directory is {.path {getwd()}}."
    ))
  }
  options <- list(...)
  if (is.null(options$fallthrough)) {
    options$fallthrough <- TRUE
  }
  router$static[[path]] <- inject(staticPath(dir, !!!options))
  router
}

#' Answer requests that match no route
#'
#' Without `route_fallback()`, 'Rust' sends a plain 404 response.
#'
#' @inheritParams route
#' @param handler Function. It can name the arguments a [route()] handler can.
#' @return The router, with the handler added.
#' @examples
#' router() |>
#'   route_get("/", "Hello") |>
#'   route_fallback(\(req) response(paste("No page at", req$path()), 404L))
#' @export
route_fallback <- function(router, handler) {
  check_router(router)
  check_function(handler)
  router$fallback <- handler
  router
}

#' Put a router under a path
#'
#' `nest_router()` adds every route in `other` to `router`, with `path` in
#' front.
#'
#' The routes keep what `other` has: its layers, state and error
#' handler. They also get those of `router`. If both routers have a value,
#' the routes see the one from `other`.
#'
#' @inheritParams route
#' @param path String. The path to add in front, or `"/"` for none.
#' @param other A [router()].
#' @param layers List of functions that run before every route in `other`, and
#'   before the route's own layers. A route with a `cache` and a directory of
#'   files can't have layers, so add those to `router`.
#' @return The router, with the routes added.
#' @examples
#' users <- router() |>
#'   route_get("/", \() list("ann", "ben")) |>
#'   route_get("/{id}", \(req) list(id = req$params$id))
#'
#' # Answers /users and /users/7
#' router() |> nest_router("/users", users)
#'
#' # Every route in `users` needs the token
#' check_token <- function(req) {
#'   if (!identical(req$header("x-token"), "secret")) abort_request(401)
#' }
#' router() |> nest_router("/users", users, layers = list(check_token))
#' @export
nest_router <- function(router, path, other, layers = list()) {
  call <- current_env()
  check_router(router)
  check_path(path)
  check_router(other)
  check_layers(layers)
  whole_app <- c(
    route_fallback = !is.null(other$fallback),
    allow_cors = !is.null(other$cors),
    add_sessions = !is.null(other$sessions),
    add_openapi = !is.null(other$openapi)
  )
  if (any(whole_app)) {
    cli::cli_abort(
      "Call {.fn {names(whole_app)[whole_app]}} on the outer router."
    )
  }
  if (length(layers) > 0) {
    # Rust answers these without calling R.
    open <- c(
      unlist(lapply(other$routes, \(r) if (!is.null(r$cache)) r$path)),
      names(other$static)
    )
    if (length(open) > 0) {
      cli::cli_abort(c(
        "{.arg layers} can't protect {.val {open}}.",
        i = "doorbell sends cached responses and files without calling R."
      ))
    }
  }
  routes <- lapply(other$routes, function(r) {
    r$layers <- c(layers, r$layers)
    r$path <- join_path(path, r$path)
    check_path_params(r$path, call = call)
    r$state <- merge_values(other$state, r$state)
    r$content_types <- merge_types(other$content_types, r$content_types)
    r$on_error <- r$on_error %||% other$on_error
    r$tag <- r$tag %||% if (path != "/") gsub("^/|/$", "", path)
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
  app <- x
  x <- add_openapi_routes(x)
  methods <- vapply(x$routes, `[[`, "", "method")
  column <- \(method) formatC(method, width = -max(6, nchar(methods)) - 1)
  routes <- vapply(
    x$routes,
    function(r) {
      layers <- length(r$layers)
      note <- switch(
        r$type,
        fixed = "fixed response",
        channel = "event channel",
        handler = if (is.null(r$cache)) {
          NULL
        } else if (is.infinite(r$cache)) {
          "cached"
        } else {
          paste0("cached for ", r$cache, "s")
        }
      )
      note <- c(
        note,
        if (layers > 0) paste(layers, if (layers == 1) "layer" else "layers")
      )
      paste0(
        column(r$method),
        r$path,
        if (length(note) > 0) paste0("  # ", toString(note))
      )
    },
    ""
  )
  static <- vapply(
    names(x$static),
    \(p) paste0(column("FILES"), p, "  # ", x$static[[p]]$path),
    ""
  )
  fallback <- if (!is.null(x$fallback)) {
    paste0(column("*"), "any other path  # fallback")
  }
  extras <- c(
    if (!is.null(x$sessions)) "sessions",
    if (!is.null(x$cors)) paste("CORS for", toString(x$cors$origins)),
    if (!is.null(x$on_error)) "error handler",
    if (length(x$state) > 0) paste("state:", toString(names(x$state)))
  )
  cat("<router>\n")
  cat(
    paste0("  ", c(routes, static, fallback), "\n", recycle0 = TRUE),
    paste0("  + ", extras, "\n", recycle0 = TRUE),
    sep = ""
  )
  invisible(app)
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

# Other frameworks write `:id` and `*`, which are ordinary text here.
check_pattern <- function(path) {
  if (grepl("/(:|\\*|<)", path)) {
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

check_seconds <- function(x, arg = caller_arg(x), call = caller_env()) {
  check_number_decimal(x, arg = arg, call = call)
  if (x <= 0) {
    cli::cli_abort("{.arg {arg}} must be positive.", call = call)
  }
}

check_layers <- function(x, call = caller_env()) {
  if (!is.list(x) || !all(vapply(x, is.function, NA))) {
    cli::cli_abort("{.arg layers} must be a list of functions.", call = call)
  }
}

# Give 'Rust' the route table. Handlers get a number, which each event returns.
compile_router <- function(router, call = caller_env()) {
  router <- add_openapi_routes(router)
  answers_options <- vapply(router$routes, \(r) r$method == "OPTIONS", NA)
  if (!is.null(router$cors) && any(answers_options)) {
    cli::cli_abort(
      "{.fn allow_cors} answers every {.val OPTIONS} request, so a route can't.",
      call = call
    )
  }
  table <- HttpRouter$new()
  handlers <- list()
  pages <- .doorbell$pages
  add_handler <- function(r, router, wrap_page = NULL) {
    compiled <- compile_route(r, router, wrap_page, call = call)
    handlers[[length(handlers) + 1L]] <<- compiled
    length(handlers)
  }
  max_bytes <- getOption("doorbell.cache_max_bytes", 64 * 1024^2)
  add_to_table <- function(r, router, wrap_page = NULL) {
    checked <- length(r$layers) > 0
    if (r$type == "fixed") {
      if (checked) {
        r$type <- "handler"
        value <- r$handler
        r$handler <- structure(\() value, class = "doorbell_constant")
      } else {
        types <- merge_types(router$content_types, r$content_types)
        r$handler <- encode_response(r$handler, types)
      }
    }
    switch(
      r$type,
      fixed = table$fixed(r$method, r$path, unclass(r$handler)),
      channel = table$channel(
        r$method,
        r$path,
        r$handler,
        if (checked) add_handler(r, router) else 0L
      ),
      socket = {
        id <- add_handler(r, router)
        table$socket(r$path, id, r$origins, handlers[[id]]$is_gated)
      },
      handler = table$handler(
        r$method,
        r$path,
        add_handler(r, router, wrap_page),
        r$cache %||% 0,
        max_bytes
      )
    )
  }
  withCallingHandlers(
    {
      for (r in router$routes) {
        add_to_table(r, router, pages$wrap)
      }
      for (r in pages$routes$routes) {
        add_to_table(r, pages$routes)
      }
    },
    # An error from 'Rust' has an internal call.
    simpleError = \(e) cli::cli_abort("{conditionMessage(e)}", call = call)
  )
  if (!is.null(router$fallback)) {
    fallback <- list(
      type = "handler",
      path = "/",
      handler = router$fallback
    )
    table$fallback(add_handler(fallback, router))
  }
  list(table = table, handlers = handlers)
}
