# How a route runs
#
# When a RouterServer starts, it turns `\(req) ...` into a call that passes the
# arguments the function names, and puts the layers in front of the handler.
#
# `ptr` is the request that 'Rust' made. Handlers get the `req` that
# new_request() wraps around it.

# The type of each parameter by name, or `NA` for one without a type.
path_types <- function(path) {
  found <- regmatches(path, gregexpr("\\{\\*?[^{}]+\\}", path))[[1]]
  found <- gsub("^\\{\\*?|\\}$", "", found)
  types <- rep(NA_character_, length(found))
  is_typed <- grepl(":", found, fixed = TRUE)
  types[is_typed] <- sub("^[^:]*:", "", found[is_typed])
  names(types) <- sub(":.*", "", found)
  types
}

path_params <- function(path) names(path_types(path))

# `/users/{id:int}` becomes `/users/{id}`.
untyped_path <- function(path) {
  gsub("(\\{[^{}:]*):[^{}]*\\}", "\\1}", path)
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
  types <- path_types(path)
  unknown <- setdiff(types, c(NA, "int", "dbl", "chr"))
  if (length(unknown) > 0) {
    cli::cli_abort(
      c(
        "Unknown type {.val {unknown}} in {.val {path}}.",
        i = "Use {.val int}, {.val dbl}, or {.val chr}."
      ),
      call = call
    )
  }
  if (grepl("\\{\\*[^{}:]*:(int|dbl)\\}", path)) {
    cli::cli_abort(
      "The rest of the path is always text, so it can't have a type in {.val {path}}.",
      call = call
    )
  }
}

is_promising <- function(x) is.object(x) && promises::is.promising(x)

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

# The `content_type` of a route is for the values that don't have their own.
with_type <- function(value, content_type) {
  if (is.null(value) || is_response(value)) {
    return(value)
  }
  if (is_promising(value)) {
    return(promises::then(value, \(value) with_type(value, content_type)))
  }
  response(value, content_type = content_type)
}
