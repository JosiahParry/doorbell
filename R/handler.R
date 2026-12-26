# How a route runs
#
# compile_route() turns `\(req) ...` into a call that passes the arguments the
# function names, and puts the layers in front of the handler.
#
# `ptr` is the request that 'Rust' made. Handlers get the `req` that
# new_request() wraps around it.

path_params <- function(path) {
  found <- regmatches(path, gregexpr("\\{\\*?[^{}]+\\}", path))[[1]]
  gsub("^\\{\\*?|\\}$", "", found)
}

check_path_params <- function(path, call = caller_env()) {
  params <- path_params(path)
  twice <- unique(params[duplicated(params)])
  if (length(twice) > 0) {
    cli::cli_abort(
      "Path parameter {.val {twice}} is used twice in {.val {path}}.",
      call = call
    )
  }
}

is_promising <- function(x) is.object(x) && promises::is.promising(x)

# Returns what the event loop needs for one route:
# * `run(ptr, params)` gives a value that reply() can send.
# * `recover(error, ptr, params)` does too.
# * `open(ws)` starts a WebSocket.
# * `sessions` and `types` are for reply().
#
# `wrap_page()` comes from register_pages(). It wraps the handler of a `GET` route.
compile_route <- function(r, router, wrap_page = NULL, call = caller_env()) {
  route <- list(
    path = r$path,
    state = merge_values(router$state, r$state),
    types = merge_types(router$content_types, r$content_types),
    sessions = router$sessions,
    is_cached = !is.null(r$cache)
  )
  # For the log.
  place <- if (r$path == "/" && is.null(r$method)) {
    "the fallback"
  } else {
    paste(r$method, r$path)
  }
  # Building the call once keeps each request cheap and reports a misspelled
  # argument when the app starts. `extra` is the WebSocket or the error.
  compile <- function(f, what, extra = character()) {
    known <- c(extra, "req", "state")
    args <- formals(args(f))
    wanted <- intersect(names(args), known)
    required <- names(args)[vapply(args, is_missing, NA)]
    unknown <- setdiff(required, c(wanted, "..."))
    if (length(unknown) > 0) {
      name <- unknown[[1]]
      code <- if (name %in% path_params(route$path)) {
        sprintf("req$params$%s", name)
      } else if (name %in% c("params", "query", "body", "session")) {
        sprintf("req$%s", name)
      } else if (name %in% names(route$state)) {
        sprintf("state$%s", name)
      }
      cli::cli_abort(
        c(
          "{what} {.val {r$path}} asks for {.arg {unknown}}, which doorbell doesn't
           pass.",
          i = "It can name {.arg {known}}.",
          i = if (!is.null(code)) "Use {.code {code}}."
        ),
        call = call
      )
    }
    values <- set_names(
      lapply(wanted, \(x) {
        if (x %in% c("req", "state")) as.name(x) else quote(extra)
      }),
      wanted
    )
    scope <- env(ns_env("doorbell"), f = f, state = route$state, route = route)
    run <- new_function(
      pairlist2(req = , extra = ),
      call2(quote(f), !!!values),
      scope
    )
    # The same call for a route without layers, where it is all that runs.
    # A handler can read `req` long after it returns, so make it first.
    call_f <- call2(quote(f), !!!values)
    if ("req" %in% wanted) {
      make_req <- quote(req <- new_request(ptr, params, route))
      call_f <- call2("{", make_req, call_f)
    }
    direct <- new_function(pairlist2(ptr = , params = ), call_f, scope)
    list(run = run, direct = direct)
  }
  handler <- switch(
    r$type,
    handler = compile(r$handler, "The handler for"),
    socket = compile(r$handler, "The handler for", "ws")
  )
  layers <- lapply(
    seq_along(r$layers),
    \(i) compile(r$layers[[i]], paste("Layer", i, "of"))$run
  )
  on_error <- r$on_error %||% router$on_error
  if (!is.null(on_error)) {
    on_error <- compile(on_error, "The error handler for", "error")$run
  }

  request <- function(ptr, params) new_request(ptr, params, route)

  recover <- function(error, ptr, params) {
    error <- as_condition(error)
    if (is.null(on_error) || inherits(error, "doorbell_abort")) {
      return(error_reply(error, place))
    }
    failed <- function(e) {
      e <- as_condition(e)
      if (!inherits(e, "doorbell_abort")) {
        log_error(error, place)
        message("doorbell: the error handler also failed")
      }
      error_reply(e, place)
    }
    req <- request(ptr, params)
    attempt(on_error(req, error), failed)
  }

  # What to do once the layers let the request through.
  finish <- if (r$type == "handler") handler$run else \(req) proceed
  is_page <- !is.null(wrap_page) &&
    identical(r$method, "GET") &&
    is.null(r$cache) &&
    !inherits(r$handler, "doorbell_constant")
  if (is_page) {
    check <- function(req, page) {
      later <- request(req$.ptr, page$params)
      later$query <- page$query
      later$query_string <- page$query_string
      later$path <- page$path
      attempt(run_layers(layers, later, \(req) NULL), \(e) {
        error_reply(e, place)
      })
    }
    finish <- wrap_page(handler$run, list(state = route$state, check = check))
  }

  run <- if (length(layers) > 0) {
    \(ptr, params) run_layers(layers, request(ptr, params), finish)
  } else if (is_page) {
    function(ptr, params) {
      req <- request(ptr, params)
      finish(req)
    }
  } else {
    handler$direct
  }

  list(
    run = run,
    recover = recover,
    request = request,
    open = \(ws) handler$run(ws$request, ws),
    is_gated = length(layers) > 0,
    place = place,
    sessions = route$sessions,
    types = route$types
  )
}

# Call each layer in turn. One that returns a response stops the request.
run_layers <- function(layers, req, finish, i = 1L) {
  force(req)
  while (i <= length(layers)) {
    value <- layers[[i]](req)
    i <- i + 1L
    if (is.null(value)) {
      next
    }
    if (is_promising(value)) {
      return(promises::then(value, function(value) {
        if (is.null(value)) {
          run_layers(layers, req, finish, i)
        } else {
          check_layer_value(value)
        }
      }))
    }
    return(check_layer_value(value))
  }
  finish(req)
}

# Going on after any other value would let a request through when a check forgets
# `response()`.
check_layer_value <- function(value) {
  if (!is_response(value)) {
    cli::cli_abort(
      c(
        "A layer must return {.code NULL} or a {.fn response}, not
         {.obj_type_friendly {value}}.",
        i = "End a layer that changes {.arg req} with {.code NULL}."
      ),
      call = NULL
    )
  }
  value
}

# Run code that can fail now or later.
attempt <- function(code, recover) {
  value <- tryCatch(code, error = recover)
  if (is_promising(value)) promises::catch(value, recover) else value
}

# Tells 'Rust' to open the connection.
proceed <- structure(list(), class = "doorbell_proceed")

is_response <- function(x) {
  is.object(x) &&
    inherits(x, c("doorbell_response", "doorbell_stream", "doorbell_events"))
}

merge_values <- function(outer, inner) {
  c(outer[setdiff(names(outer), names(inner))], inner)
}

# A promise can reject with any value.
as_condition <- function(x) {
  if (is_condition(x)) x else simpleError(paste(format(x), collapse = " "))
}

# Where the error happened, except in the handler itself, which `place` names.
log_error <- function(error, place) {
  call <- conditionCall(error)
  in_handler <- is.call(call) && identical(call[[1]], quote(f))
  where <- if (!in_handler) format_error_call(call)
  message(
    "doorbell: error in ",
    paste(c(place, where), collapse = ", "),
    ": ",
    conditionMessage(error)
  )
}

error_reply <- function(error, place = "a handler") {
  error <- as_condition(error)
  if (inherits(error, "doorbell_abort")) {
    return(error$response)
  }
  log_error(error, place)
  response("500 Internal Server Error\n", status = 500L)
}

# What response() gives a list.
json_header <- list(`Content-Type` = "application/json")

# Send whatever a handler returned.
reply <- function(ptr, value, handler, params) {
  # The same as `as_response()` for a list, without the response in between.
  if (is.list(value) && !is.object(value) && length(handler$types) == 0L) {
    .Call(wrap__HttpRequest__send, ptr, 200L, json_header, write_json(value))
    return(invisible())
  }
  if (
    is.object(value) ||
      !(is.character(value) || is.raw(value)) ||
      !is.null(names(value))
  ) {
    if (inherits(value, "doorbell_response")) {
      # The usual case. `.subset2()` skips the search for a `$` method.
      if (!is.null(.subset2(value, "session"))) {
        value <- seal_session(value, ptr, handler$sessions)
      }
      headers <- .subset2(value, "headers")
      body <- .subset2(value, "body")
      if (is.list(body)) {
        body <- encode_body(body, headers, handler$types)
      }
      .Call(
        wrap__HttpRequest__send,
        ptr,
        .subset2(value, "status"),
        headers,
        body
      )
      return(invisible())
    } else if (inherits(value, c("doorbell_stream", "doorbell_events"))) {
      if (!is.null(value$response$session)) {
        value <- seal_session(value, ptr, handler$sessions)
      }
      return(start_stream(ptr, value))
    } else if (inherits(value, "doorbell_proceed")) {
      ptr$proceed()
      return(invisible())
    } else if (is_promising(value)) {
      # The event loop reuses its variables for the next request.
      list(ptr, handler, params)
      promises::then(value, \(value) reply(ptr, value, handler, params)) |>
        promises::catch(\(e) reply_error(ptr, e, handler, params))
      return(invisible())
    } else {
      return(reply(ptr, as_response(value), handler, params))
    }
  }
  .Call(wrap__HttpRequest__respond, ptr, value)
  invisible()
}

# The answer to an error may fail too. The plain response that follows can't.
reply_error <- function(ptr, error, handler, params) {
  value <- handler$recover(error, ptr, params)
  handler$recover <- \(error, ptr, params) error_reply(error, handler$place)
  tryCatch(
    reply(ptr, value, handler, params),
    error = \(e) {
      reply(ptr, error_reply(e, handler$place), handler, params)
    }
  )
}
