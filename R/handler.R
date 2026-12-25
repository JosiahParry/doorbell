handler_args <- c("req", "params", "query", "body")

path_params <- function(path) {
  found <- regmatches(path, gregexpr("\\{\\*?[^{}]+\\}", path))[[1]]
  gsub("^\\{\\*?|\\}$", "", found)
}

# Turn a handler into function(req, params), or function(ws, req, params) for a
# WebSocket. Building the call once keeps each request cheap and reports a
# misspelled argument when the app starts.
bind_handler <- function(
  handler,
  path,
  provided = handler_args,
  call = caller_env()
) {
  params <- path_params(path)
  clash <- intersect(params, c(handler_args, "ws"))
  if (length(clash) > 0) {
    cli::cli_abort(
      "Rename path parameter {.val {clash}}: doorbell uses that name.",
      call = call
    )
  }
  args <- formals(args(handler))
  wanted <- intersect(names(args), c(provided, params))
  required <- names(args)[vapply(args, is_missing, NA)]
  unknown <- setdiff(required, c(wanted, "..."))
  if (length(unknown) > 0) {
    cli::cli_abort(
      c(
        "Handler argument {.arg {unknown}} is not available for {.val {path}}.",
        i = "Available arguments: {.arg {c(params, provided)}}."
      ),
      call = call
    )
  }
  values <- lapply(wanted, function(name) {
    switch(
      name,
      req = ,
      params = ,
      ws = as.name(name),
      query = quote(req$query_params()),
      body = quote(read_body(req)),
      call2("$", quote(params), as.name(name))
    )
  })
  names(values) <- wanted
  signature <- c("ws"[!"body" %in% provided], "req", "params")
  new_function(
    set_names(rep(list(missing_arg()), length(signature)), signature),
    call2(quote(handler), !!!values),
    env(ns_env("doorbell"), handler = handler)
  )
}

# Add middleware and the error handler. The result either returns something
# reply() can send or fails.
compile_handler <- function(handler, middleware, on_error) {
  force(on_error)
  recover <- function(error, req) {
    error <- as_condition(error)
    if (is.null(on_error) || inherits(error, "doorbell_abort")) {
      return(error_reply(error))
    }
    tryCatch(as_response(on_error(error, req)), error = function(e) {
      message("doorbell: error in handler: ", conditionMessage(error))
      message("doorbell: the error handler also failed")
      error_reply(e)
    })
  }
  if (length(middleware) == 0) {
    return(list(run = handler, recover = recover))
  }
  attempt <- function(run) {
    force(run)
    function(req, params) {
      value <- tryCatch(as_response(run(req, params)), error = \(e) {
        recover(e, req)
      })
      if (!promises::is.promise(value)) {
        return(value)
      }
      promises::then(value, as_response) |>
        promises::catch(\(e) recover(e, req))
    }
  }
  run <- attempt(handler)
  for (wrapper in rev(middleware)) {
    run <- attempt(local({
      inner <- run
      outer <- wrapper
      function(req, params) outer(req, \() inner(req, params))
    }))
  }
  list(run = run, recover = recover)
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

# Send whatever a handler returned.
reply <- function(req, value, recover) {
  if (
    is.object(value) ||
      !(is.character(value) || is.raw(value)) ||
      !is.null(names(value))
  ) {
    if (inherits(value, "doorbell_response")) {
      # The usual case. `.subset2()` skips the search for a `$` method.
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
