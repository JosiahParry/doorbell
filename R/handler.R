# How a route runs
#
# compile_function() turns `\(id, user) ...` into a call that fills the
# arguments. Some are part of the request. The others are context values, which
# prepare() computes first, once per request, in that request's `state`.
#
# A route without hooks, sessions or context needs no state.

handler_args <- c("req", "params", "query", "body", "context")
socket_args <- c("ws", "req", "params", "query", "context")
hook_args <- handler_args
response_args <- c("response", handler_args)
error_args <- c("error", handler_args)
reserved_args <- c("session", union(response_args, c(error_args, socket_args)))

path_params <- function(path) {
  found <- regmatches(path, gregexpr("\\{\\*?[^{}]+\\}", path))[[1]]
  gsub("^\\{\\*?|\\}$", "", found)
}

check_path_params <- function(path, call = caller_env()) {
  clash <- intersect(path_params(path), reserved_args)
  if (length(clash) > 0) {
    cli::cli_abort(
      "Rename path parameter {.val {clash}}: doorbell uses that name.",
      call = call
    )
  }
}

# Context values ----------------------------------------------------------

# The values one route can use. `functions` holds the compiled ones.
new_scope <- function(values, sessions = NULL, call = caller_env()) {
  if (!is.null(sessions)) {
    values$session <- function(req) open_session(req, sessions)
  }
  env(
    values = values,
    sessions = sessions,
    functions = new_environment(),
    compiling = character(),
    call = call
  )
}

provides_function <- function(scope, name) is.function(scope$values[[name]])

compile_value <- function(scope, name) {
  if (env_has(scope$functions, name) || !provides_function(scope, name)) {
    return(invisible())
  }
  if (name %in% scope$compiling) {
    circle <- paste(c(scope$compiling, name), collapse = " -> ")
    cli::cli_abort(
      "Context values need each other: {.code {circle}}.",
      call = scope$call
    )
  }
  scope$compiling <- c(scope$compiling, name)
  compiled <- compile_function(
    scope$values[[name]],
    scope,
    handler_args,
    what = cli::format_inline("The context value {.arg {name}}")
  )
  scope$compiling <- setdiff(scope$compiling, name)
  assign(name, compiled, envir = scope$functions)
}

# Building the call once keeps each request cheap and reports a misspelled
# argument when the app starts.
compile_function <- function(
  f,
  scope,
  available,
  params = character(),
  what = "The function"
) {
  args <- formals(args(f))
  known <- c(available, params, names(scope$values))
  wanted <- intersect(names(args), known)
  required <- names(args)[vapply(args, is_missing, NA)]
  unknown <- setdiff(required, c(wanted, "..."))
  if (length(unknown) > 0) {
    cli::cli_abort(
      c(
        "{what} asks for {.arg {unknown}}, which the router doesn't have.",
        i = "It can name {.arg {known}}.",
        i = if ("session" %in% unknown) {
          "Call {.fn add_sessions} to use {.arg session}."
        }
      ),
      call = scope$call
    )
  }
  needs <- setdiff(wanted, c(available, params))
  for (name in needs) {
    compile_value(scope, name)
  }
  values <- lapply(wanted, function(name) {
    if (name %in% needs) {
      return(call2("$", quote(state$values), as.name(name)))
    }
    switch(
      name,
      req = quote(req),
      params = quote(params),
      query = quote(req$query_params()),
      body = quote(read_body(req)),
      context = quote(value_finder(state)),
      ws = quote(state$ws),
      response = quote(state$response),
      error = quote(state$error),
      call2("$", quote(params), as.name(name))
    )
  })
  names(values) <- wanted
  run <- new_function(
    pairlist2(req = , params = , state = NULL),
    call2(quote(f), !!!values),
    env(ns_env("doorbell"), f = f)
  )
  list(run = run, needs = needs, wanted = wanted)
}

new_state <- function(scope, req, params) {
  state <- new.env(parent = emptyenv())
  state$scope <- scope
  state$req <- req
  state$params <- params
  state$values <- new.env(parent = emptyenv())
  state$pending <- list()
  state
}

is_promising <- function(x) is.object(x) && promises::is.promising(x)

and_then <- function(x, f) {
  if (is_promising(x)) promises::then(x, f) else f(x)
}

# Compute values that this request doesn't have yet. Returns a promise if one
# of them is a promise, so that nobody sees an unfinished value.
prepare <- function(state, names) {
  waiting <- list()
  for (name in names) {
    if (exists(name, envir = state$values, inherits = FALSE)) {
      next
    }
    value <- state$pending[[name]] %||% compute_value(state, name)
    if (is_promising(value)) {
      waiting <- c(waiting, list(value))
    }
  }
  if (length(waiting) > 0) promises::promise_all(.list = waiting)
}

compute_value <- function(state, name) {
  keep <- function(value) {
    assign(name, value, envir = state$values)
    value
  }
  value <- if (provides_function(state$scope, name)) {
    call_function(state$scope$functions[[name]], state)
  } else {
    state$scope$values[[name]]
  }
  if (!is_promising(value)) {
    return(keep(value))
  }
  state$pending[[name]] <- promises::then(value, keep)
  state$pending[[name]]
}

call_function <- function(compiled, state) {
  if (length(compiled$needs) == 0) {
    return(compiled$run(state$req, state$params, state))
  }
  and_then(prepare(state, compiled$needs), function(ready) {
    compiled$run(state$req, state$params, state)
  })
}

# The `context` argument.
value_finder <- function(state) {
  force(state)
  function(name, default = NULL) {
    if (!name %in% names(state$scope$values)) {
      return(default)
    }
    if (!env_has(state$values, name)) {
      compile_value(state$scope, name)
      if (!is.null(prepare(state, name))) {
        cli::cli_abort(c(
          "{.arg {name}} is a promise.",
          i = "Name it as an argument, and doorbell waits for its value."
        ))
      }
    }
    state$values[[name]]
  }
}

# Routes ------------------------------------------------------------------

# Returns `run(req, params)`, whose value reply() can send, and
# `recover(error, req)`.
#
# `wrap_page()` comes from register_pages(). It wraps the handler of a `GET` route.
compile_route <- function(r, router, wrap_page = NULL, call = caller_env()) {
  scope <- new_scope(
    merge_values(router$context, r$context),
    router$sessions,
    call = call
  )
  at <- cli::format_inline("{.val {r$path}}")
  params <- path_params(r$path)
  clash <- intersect(params, names(scope$values))
  if (length(clash) > 0) {
    cli::cli_abort(
      "Rename the path parameter {.val {clash}} in {at}: a context value has
       that name.",
      call = call
    )
  }
  compile <- function(f, available, what, params = character()) {
    compile_function(f, scope, available, params, paste(what, at))
  }
  handler <- switch(
    r$type,
    handler = compile(r$handler, handler_args, "The handler for", params),
    socket = compile(r$handler, socket_args, "The handler for", params),
    list(needs = character())
  )
  on_request <- lapply(
    c(router$on_request, r$on_request),
    \(f) compile(f, hook_args, "An `on_request()` function for")
  )
  on_response <- lapply(
    rev(c(router$on_response, r$on_response)),
    \(f) compile(f, response_args, "An `on_response()` function for")
  )
  on_error <- r$on_error %||% router$on_error
  if (!is.null(on_error)) {
    on_error <- compile(on_error, error_args, "The `on_error()` function for")
  }
  if (!is.null(r$cache)) {
    check_cached_values(c(list(handler), on_response), scope, at)
  }

  recover <- function(error, req, state = new_state(scope, req, list())) {
    error <- as_condition(error)
    if (is.null(on_error) || inherits(error, "doorbell_abort")) {
      return(error_reply(error))
    }
    state$error <- error
    failed <- function(e) {
      message("doorbell: error in handler: ", conditionMessage(error))
      message("doorbell: the error handler also failed")
      error_reply(as_condition(e))
    }
    attempt(and_then(call_function(on_error, state), as_response), failed)
  }

  open <- function(ws, req, params) {
    state <- take_pending(req$id()) %||% new_state(scope, req, params)
    state$ws <- ws
    handler$run(req, params, state)
  }

  is_gate <- r$type %in% c("socket", "channel")
  is_gated <- length(on_request) > 0 ||
    length(handler$needs) > 0 ||
    uses_state(list(handler))
  is_page <- !is.null(wrap_page) &&
    identical(r$method, "GET") &&
    is.null(r$cache) &&
    !inherits(r$handler, "doorbell_constant")
  is_plain <- length(on_request) == 0 &&
    length(on_response) == 0 &&
    length(handler$needs) == 0 &&
    length(on_error$needs) == 0 &&
    !uses_state(c(list(handler), list(on_error)))
  ask_hooks <- function(state, finish, i = 1L) {
    if (i > length(on_request)) {
      return(finish(state))
    }
    and_then(call_function(on_request[[i]], state), function(value) {
      if (is.null(value)) {
        return(ask_hooks(state, finish, i + 1L))
      }
      check_hook_value(value, "on_request")
      value
    })
  }

  check <- function(req) {
    state <- new_state(scope, req, list())
    attempt(ask_hooks(state, \(state) NULL), error_reply)
  }
  if (is_page) {
    details <- function(req, params, state) {
      state <- state %||% new_state(scope, req, params)
      list(context = value_finder(state), check = check)
    }
    # `wrap_page()` may evaluate its argument later.
    unwrapped <- handler$run
    handler$run <- wrap_page(unwrapped, details)
  }
  if (is_plain) {
    run <- if (is.null(router$sessions)) {
      handler$run
    } else {
      seal_result(handler$run, scope)
    }
    return(list(run = run, recover = recover, open = open, is_gated = FALSE))
  }

  finish <- if (is_gate) {
    function(state) {
      and_then(prepare(state, handler$needs), function(ready) {
        if (r$type == "socket") {
          assign(state$req$id(), state, envir = .doorbell$pending)
        }
        proceed
      })
    }
  } else {
    function(state) and_then(call_function(handler, state), as_response)
  }

  change <- function(state, response, i = 1L) {
    if (identical(response, proceed)) {
      return(response)
    }
    if (i > length(on_response)) {
      return(seal_session(response, state))
    }
    state$response <- response
    changed <- attempt(
      and_then(call_function(on_response[[i]], state), function(value) {
        if (is.null(value)) {
          return(response)
        }
        check_hook_value(value, "on_response")
        value
      }),
      \(e) recover(e, state$req, state)
    )
    and_then(changed, \(response) change(state, response, i + 1L))
  }

  run <- function(req, params) {
    state <- new_state(scope, req, params)
    response <- attempt(ask_hooks(state, finish), \(e) recover(e, req, state))
    and_then(response, \(response) change(state, response))
  }
  list(run = run, recover = recover, open = open, is_gated = is_gated)
}

seal_result <- function(run, scope) {
  force(run)
  force(scope)
  function(req, params) {
    value <- run(req, params)
    if (!is.object(value)) {
      return(value)
    }
    and_then(value, function(value) {
      value <- as_response(value)
      if (is.null(session_changes(value))) {
        return(value)
      }
      seal_session(value, new_state(scope, req, params))
    })
  }
}

# `context` works only with a state.
uses_state <- function(compiled) {
  any(vapply(compiled, \(x) "context" %in% x$wanted, NA))
}

# Run code that can fail now or later.
attempt <- function(code, recover) {
  value <- tryCatch(code, error = recover)
  if (is_promising(value)) promises::catch(value, recover) else value
}

# Tells 'Rust' to open the connection.
proceed <- structure(list(), class = "doorbell_proceed")

is_response <- function(x) {
  inherits(x, c("doorbell_response", "doorbell_stream", "doorbell_events"))
}

# A check that returns `list(error = "no")` must not let the request through.
check_hook_value <- function(value, hook) {
  if (!is_response(value)) {
    cli::cli_abort(c(
      "An {.fn {hook}} function returned {.obj_type_friendly {value}}.",
      i = "Return {.code NULL}, or a response such as {.fn respond_json}."
    ))
  }
}

# One visitor's answer would go to everyone.
check_cached_values <- function(compiled, scope, at) {
  used <- unique(unlist(lapply(compiled, `[[`, "needs")))
  repeat {
    more <- unlist(lapply(used, \(name) scope$functions[[name]]$needs))
    if (all(more %in% used)) {
      break
    }
    used <- union(used, more)
  }
  personal <- c(
    Filter(\(name) provides_function(scope, name), used),
    if (uses_state(compiled)) "context"
  )
  if (length(personal) > 0) {
    cli::cli_abort(
      c(
        "The cached route {at} can't use {.arg {personal}}.",
        i = "The value can differ between visitors, and the cache sends one
             response to all of them."
      ),
      call = scope$call
    )
  }
}

merge_values <- function(outer, inner) {
  c(outer[setdiff(names(outer), names(inner))], inner)
}

# A promise can reject with any value.
as_condition <- function(x) {
  if (is_condition(x)) x else simpleError(paste(format(x), collapse = " "))
}

error_reply <- function(error) {
  if (inherits(error, "doorbell_abort")) {
    return(error$response)
  }
  message("doorbell: error in handler: ", conditionMessage(error))
  respond("500 Internal Server Error\n", status = 500L)
}

stop_without_sessions <- function() {
  cli::cli_abort(
    "Call {.fn add_sessions} on the router to use {.fn set_session}."
  )
}

# Send whatever a handler returned.
reply <- function(req, value, recover) {
  if (
    is.object(value) ||
      !(is.character(value) || is.raw(value)) ||
      !is.null(names(value))
  ) {
    if (inherits(value, "doorbell_response")) {
      # The usual case. `.subset2()` skips the search for a `$` method.
      if (!is.null(.subset2(value, "session"))) {
        stop_without_sessions()
      }
      .Call(
        wrap__HttpRequest__send,
        req,
        .subset2(value, "status"),
        .subset2(value, "headers"),
        .subset2(value, "body")
      )
      return(invisible())
    } else if (inherits(value, c("doorbell_stream", "doorbell_events"))) {
      return(start_stream(req, value))
    } else if (inherits(value, "doorbell_proceed")) {
      if (!req$proceed()) {
        take_pending(req$id())
      }
      return(invisible())
    } else if (is.object(value) && promises::is.promising(value)) {
      fail <- \(e) reply(req, recover(e, req), recover)
      promises::then(value, \(value) reply(req, value, recover)) |>
        promises::catch(fail)
      return(invisible())
    } else {
      return(reply(req, as_response(value), recover))
    }
  }
  .Call(wrap__HttpRequest__respond, req, value)
  invisible()
}
