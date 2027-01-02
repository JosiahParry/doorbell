#' Create a router
#'
#' Add routes with [route()], then start the app with [serve()].
#' R is used only for routes with a function handler.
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
      fallback_layers = list(),
      layers = list(),
      state = list(),
      content_types = list(),
      on_error = NULL,
      sessions = NULL,
      cors = NULL,
      openapi = NULL,
      mcp = NULL
    ),
    class = "doorbell_router"
  )
}

#' Add a route
#'
#' Use `route_get()`, `route_post()`, `route_put()`, `route_patch()` and
#' `route_delete()` for one method, and `route()` for any.
#'
#' # Paths
#'
#' Write `{name}` for one path segment and `{*name}` for the rest of the path,
#' as in `"/users/{id}"` and `"/files/{*path}"`.
#'
#' A parameter is a string. To convert it, add a type:
#' * `{id:int}`: an integer. Use a string for an ID with leading zeros.
#' * `{depth:dbl}`: a number
#' * `{name:chr}`: a string, the same as `{name}`
#'
#' If the text isn't a value of that type, the path doesn't match the route.
#' Clients get a 404 response for an unknown path, and a 405 for a known path with
#' another method. `GET` routes are also for `HEAD` requests.
#'
#' # Handlers
#'
#' Write a handler with any of these arguments, in any order:
#'
#' * `req`, the [request], with the path parameters, the query string and the body
#' * `state`, the values from [add_state()]
#'
#' Any other argument without a default is an error in [serve()].
#'
#' To read a large upload in chunks, wrap the handler in [stream_request()].
#'
#' Return text to send it as it is, a data frame or list to send JSON, and
#' 'htmltools' tags to send HTML, as in [as_response()]. Use [response()] to set the
#' status, the headers, or the format. You can also return a promise, a
#' [stream_response()] or a [stream_events()].
#'
#' Any other handler is a fixed response. It is converted once and sent without R.
#'
#' # Layers
#'
#' Use `layers` to check requests before the handler, such as whether somebody is
#' signed in. They are called in order, with the same arguments.
#'
#' Return `NULL` from a layer to continue. Return a [response()], or call
#' [abort_request()], to send that and skip the rest. Any other value is an error.
#' You can also return a promise.
#'
#' To store a value for the next layers and the handler, write
#' `req$user <- find_user(req)`, and end the layer with `NULL`, because the value of
#' an assignment in R is the assigned object.
#'
#' To use a layer for every route below a line, see [add_layer()].
#'
#' # Caching
#'
#' Use the `cache` argument to store a response in memory on the server. For
#' example, set `cache = 60` to cache the response for 60 seconds. Doorbell serves
#' cached responses from Rust without calling R.
#'
#' Doorbell caches each path, query string, and `Accept` header separately.
#' Simultaneous requests for the same response only call the handler once.
#'
#' Note that every client gets the same cached response. Do not use cookies in a
#' cached handler.
#'
#' Doorbell does not cache:
#' * requests with an `Authorization` header
#' * responses that set a cookie
#' * responses with a `Cache-Control` of `no-store`, `no-cache`, or `private`
#' * responses with a `Vary` header other than `Accept`
#' * errors, files, and streams
#'
#' @param router A [router()].
#' @param method Character vector. HTTP methods, such as `"GET"`.
#' @param path String. A path that starts with `/`.
#' @param handler A function, an [event_channel()], or a fixed response.
#' @param layers List of functions to call before `handler`.
#' @param cache Number. Seconds to cache responses, or `NULL`.
#' @param docs Bool. Show the route in the documentation from [add_openapi()]? To
#'   describe it, write a comment above it.
#' @param content_type String. The `Content-Type` of the values you return, unless you
#'   return a [response()].
#' @return The router, with the route added.
#' @examples
#' app <- router() |>
#'   route_get("/health", "ok") |>
#'   route_get("/users/{id}", \(req) list(id = req$params$id)) |>
#'   route_get("/search", \(req) paste("Results for", req$query$q)) |>
#'   route_post("/users", \(req) response(req$body, status = 201L)) |>
#'   route_get("/cars", \() mtcars, cache = 60) |>
#'   route_get("/page", \() "<h1>Hello</h1>", content_type = "text/html")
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
  docs = TRUE,
  content_type = NULL
) {
  add_route(router, method, path, handler, layers, cache, docs, content_type)
}

#' @rdname route
#' @export
route_get <- function(
  router,
  path,
  handler,
  layers = list(),
  cache = NULL,
  docs = TRUE,
  content_type = NULL
) {
  add_route(router, "GET", path, handler, layers, cache, docs, content_type)
}

#' @rdname route
#' @export
route_post <- function(
  router,
  path,
  handler,
  layers = list(),
  docs = TRUE,
  content_type = NULL
) {
  add_route(
    router,
    "POST",
    path,
    handler,
    layers,
    docs = docs,
    content_type = content_type
  )
}

#' @rdname route
#' @export
route_put <- function(
  router,
  path,
  handler,
  layers = list(),
  docs = TRUE,
  content_type = NULL
) {
  add_route(
    router,
    "PUT",
    path,
    handler,
    layers,
    docs = docs,
    content_type = content_type
  )
}

#' @rdname route
#' @export
route_patch <- function(
  router,
  path,
  handler,
  layers = list(),
  docs = TRUE,
  content_type = NULL
) {
  add_route(
    router,
    "PATCH",
    path,
    handler,
    layers,
    docs = docs,
    content_type = content_type
  )
}

#' @rdname route
#' @export
route_delete <- function(
  router,
  path,
  handler,
  layers = list(),
  docs = TRUE,
  content_type = NULL
) {
  add_route(
    router,
    "DELETE",
    path,
    handler,
    layers,
    docs = docs,
    content_type = content_type
  )
}

add_route <- function(
  router,
  method,
  path,
  handler,
  layers = list(),
  cache = NULL,
  docs = TRUE,
  content_type = NULL,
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
  layers <- c(router$layers, layers)
  check_bool(docs, call = call)
  check_string(content_type, allow_null = TRUE, call = call)
  # What the caller wrote for `handler`.
  name <- substitute(handler, call)
  type <- if (is.function(handler)) {
    "handler"
  } else if (inherits(handler, "SseChannel")) {
    "channel"
  } else {
    "fixed"
  }
  if (
    inherits(handler, "doorbell_stream_request") &&
      any(toupper(method) %in% c("GET", "HEAD"))
  ) {
    cli::cli_abort(
      "{.fn stream_request} can't handle {.val GET} or {.val HEAD}, which have no body.",
      call = call
    )
  }
  if (type == "channel" && !is.null(content_type)) {
    cli::cli_abort(
      "{.arg content_type} can't change the type of an {.fn event_channel}.",
      call = call
    )
  }
  if (type == "fixed") {
    if (!is.null(content_type)) {
      handler <- with_type(handler, content_type)
    }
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
          i = "doorbell sends a cached response without calling R.",
          i = if (length(router$layers) > 0) {
            "Write the route above {.fn add_layer}."
          }
        ),
        call = call
      )
    }
  }
  # What add_described_routes() needs to find the comment above this call.
  written <- {
    files <- list(attr(attr(handler, "srcref"), "srcfile"))
    for (i in seq_len(sys.nframe() - 2L)) {
      fun <- sys.function(i)
      files <- c(
        files,
        attr(attr(fun, "srcref"), "srcfile"),
        attr(attr(sys.call(i), "srcref"), "srcfile"),
        if (identical(fun, base::source)) {
          file <- sys.frame(i)$ofile
          if (is_string(file) && file.exists(file)) normalizePath(file)
        }
      )
    }
    args <- commandArgs(FALSE)
    script <- c(
      sub("^--file=", "", grep("^--file=", args, value = TRUE)),
      args[which(args == "-f") + 1L]
    )
    script <- gsub("~+~", " ", script, fixed = TRUE)
    list(
      call = utils::removeSource(sys.call(-1)),
      env = caller_env(2),
      line = attr(handler, "srcref")[1],
      files = unique(c(files, normalizePath(script[file.exists(script)])))
    )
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
      sends = content_type,
      written = written,
      name = if (is.symbol(name)) as.character(name)
    )
  }
  router
}

#' Accept WebSocket connections
#'
#' `handler` is called once per connection, with any of the arguments `ws`, a
#' [WebSocket], and those of a [route()] handler. Use `layers` to reject a connection
#' before it is opened.
#'
#' People can open a WebSocket to your server from a page on any site, and their
#' cookies are sent with it. Set `origins` if you read a cookie in the handler.
#'
#' @inheritParams route
#' @param handler Function. Set callbacks on `ws` in it.
#' @param origins Character vector. Sites whose pages may connect, such as
#'   `"https://example.com"`, or `"*"` for any. Pages on other sites get a 403
#'   response. Clients that aren't browsers are always accepted.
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
  layers <- c(router$layers, layers)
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
#' Files are served without R, so people can load them while R is busy. If there is no
#' file for a path, your other routes are used.
#'
#' Every file in `dir` is public, including hidden files such as `.Renviron` and the
#' targets of symbolic links. Use a directory that contains only public files.
#'
#' By default, browsers keep a file for a day, so people can get an old copy after
#' you change it. To check for a new version each time, use `max_age = 0`.
#'
#' @inheritParams route
#' @param path String. The path where the files start, such as `"/assets"`.
#' @param dir String. The directory.
#' @param ... Options for [staticPath()], such as `headers`.
#' @param max_age Number. How long browsers can keep a file, in seconds. Use `NULL`
#'   to let the browser choose. A `Cache-Control` in `headers` is used instead.
#' @return The router, with the directory added.
#' @examples
#' site <- system.file("example-static-site", package = "doorbell")
#' router() |> route_static("/", site)
#'
#' # Keep files for an hour
#' router() |> route_static("/", site, max_age = 3600)
#' @export
route_static <- function(router, path, dir, ..., max_age = 86400) {
  check_router(router)
  check_path(path)
  check_string(dir)
  check_number_whole(
    max_age,
    min = 0,
    allow_infinite = FALSE,
    allow_null = TRUE
  )
  if (!file.exists(dir)) {
    cli::cli_abort(c(
      "Can't find directory {.path {dir}}.",
      i = "The working directory is {.path {getwd()}}."
    ))
  }
  if (length(router$layers) > 0) {
    cli::cli_abort(c(
      "Layers can't protect the files at {.val {path}}.",
      i = "doorbell sends files without calling R.",
      i = "Write {.fn route_static} above {.fn add_layer}."
    ))
  }
  options <- list(...)
  if (is.null(options$fallthrough)) {
    options$fallthrough <- TRUE
  }
  is_set <- "cache-control" %in% tolower(names(options$headers))
  if (!is.null(max_age) && !is_set) {
    options$headers <- c(
      as.list(options$headers),
      list("Cache-Control" = sprintf("public, max-age=%.0f", max_age))
    )
  }
  router$static[[path]] <- inject(staticPath(dir, !!!options))
  router
}

#' Respond to requests that match no route
#'
#' Without `route_fallback()`, clients get a plain 404 response.
#'
#' @inheritParams route
#' @param handler Function, with the same arguments as a [route()] handler.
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
  router$fallback_layers <- router$layers
  router
}

#' Call a function before every route below
#'
#' Use `add_layer()` to call `layer` before the handler of each route that you add
#' after it. Routes above it aren't affected.
#'
#' Layers are called from top to bottom, and then the `layers` of a single [route()].
#'
#' A layer also applies to what you add below it with [nest_router()],
#' [route_websocket()], [route_fallback()], [add_openapi()], [add_mcp()] and
#' [add_oidc()]. So write `add_oidc()` above a layer that redirects visitors to the
#' sign-in page. A layer that you add to a nested router applies only to that router.
#'
#' You can't protect files and cached responses with a layer, because they are sent
#' without R. Write [route_static()] and routes with a `cache` above `add_layer()`.
#' Below it, they are an error.
#'
#' @inheritParams route
#' @param layer Function. See the section about layers in [route()].
#' @return The router. The layer applies to what you add next.
#' @examples
#' log_request <- function(req) message(req$method(), " ", req$path())
#'
#' check_token <- function(req) {
#'   if (!identical(req$header("authorization"), "Bearer secret")) {
#'     abort_request(401L)
#'   }
#' }
#'
#' router() |>
#'   route_get("/health", "ok") |>
#'   add_layer(log_request) |>
#'   route_get("/", "Hello") |>
#'   add_layer(check_token) |>
#'   route_get("/cars", \() mtcars)
#' @export
add_layer <- function(router, layer) {
  check_router(router)
  check_function(layer)
  router$layers <- c(router$layers, list(layer))
  router
}

#' Put a router under a path
#'
#' Use `nest_router()` to add every route in `other` to `router`, with `path` in
#' front.
#'
#' The layers, state and error handler of both routers apply to the routes in
#' `other`. If both routers have a value with the same name, handlers in `other` get
#' the one from `other`.
#'
#' @inheritParams route
#' @param path String. The path to add in front, or `"/"` for none.
#' @param other A [router()].
#' @param layers List of functions to call before every route in `other`, and
#'   before the route's own layers. You can't use layers for a route with a `cache`
#'   or a directory of files, so add those to `router`.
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
  layers <- c(router$layers, layers)
  whole_app <- c(
    route_fallback = !is.null(other$fallback),
    allow_cors = !is.null(other$cors),
    add_sessions = !is.null(other$sessions),
    add_openapi = !is.null(other$openapi),
    add_mcp = !is.null(other$mcp)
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
        "Layers can't protect {.val {open}}.",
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
  if (nzchar(prefix) && path == "/") prefix else sprintf("%s%s", prefix, path)
}

#' Allow requests from other sites
#'
#' Use `allow_cors()` to add cross-origin resource sharing (CORS) headers to every
#' response, and to respond to `OPTIONS` requests without R.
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
  x <- add_described_routes(x, read = FALSE)
  methods <- vapply(x$routes, `[[`, "", "method")
  column <- \(method) formatC(method, width = -max(6, nchar(methods)) - 1)
  count_layers <- function(n) {
    if (n > 0) paste(n, if (n == 1) "layer" else "layers")
  }
  routes <- vapply(
    x$routes,
    function(r) {
      note <- switch(
        r$type,
        fixed = "fixed response",
        channel = "event channel",
        handler = if (is.null(r$cache)) {
          NULL
        } else if (is.infinite(r$cache)) {
          "cached"
        } else {
          sprintf("cached for %ss", r$cache)
        }
      )
      note <- c(note, count_layers(length(r$layers)))
      paste0(
        column(r$method),
        r$path,
        if (length(note) > 0) sprintf("  # %s", toString(note))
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
    note <- c("fallback", count_layers(length(x$fallback_layers)))
    sprintf("%sany other path  # %s", column("*"), toString(note))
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
