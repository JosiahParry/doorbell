#' Document an API
#'
#' Use `add_openapi()` to serve an OpenAPI 3.1 document of the routes, and a page to
#' read it, made with [Scalar](https://scalar.com). Routes that you add later are
#' included.
#'
#' The document contains the method, the path and the path parameters of every
#' [route()]. The summary is the name of the handler: `list_tasks` is "List
#' tasks". Files, WebSockets and [route_fallback()] aren't in it. Use
#' `docs = FALSE` to leave out a route.
#'
#' # Comments
#'
#' Write a comment that starts with `#'` directly above a route to describe it.
#' Write the summary in the first paragraph, then the description, in Markdown, then
#' the tags:
#' * `@param id 1L`: a path parameter
#' * `@query n 10L`: a query parameter
#' * `@body list(name = "Ann")`: an example of `req$body`
#' * `@returns mtcars`: an example of what the handler returns. The status is 200,
#'   unless you write another one, as in `@returns 201 mtcars`.
#' * `@error 404 "No such car"`: an error status, and an example of the response
#' * `@tag name`: the group to show the route in. By default, this is the path from
#'   [nest_router()].
#' * `@deprecated`, and other fields of an OpenAPI operation, such as
#'   `@operationId "list_cars"`
#' * `@tool`: a tool for language models. See [add_mcp()].
#'
#' Write each value as an example in R code. The type is that of the example: `1L` is
#' an integer, `1` is a number, and a data frame is an array of objects. Describe the
#' value after `#`. Requests and responses aren't checked against the comment.
#'
#' Lists and data frames are JSON, and strings are plain text. For another content
#' type, use `@body("text/csv")`, `@returns("image/png")` or
#' `@error("text/html") 404`. The example is optional there. To document several types
#' for one status, write a line for each.
#'
#' The comments are read from your file when you start the server with `Rscript`,
#' [source()] or [launch_server()]. Comments on routes that you paste into the
#' console are ignored, with a warning if possible.
#'
#' In a package, write `#*` instead of `#'`, which 'roxygen2' reads, and add
#' `KeepSource: yes` to `DESCRIPTION`.
#'
#' # The page
#'
#' You need an internet connection to load Scalar on the page, but not for the
#' document.
#'
#' @inheritParams route
#' @param title String. The name of the API.
#' @param version String. The version of the API.
#' @param path String. Where to serve the document.
#' @param page String. Where to serve the page, or `NULL` for no page.
#' @param layers List of functions to call before both, such as a check that
#'   somebody is signed in.
#' @param ... Other fields of the document, such as `servers`.
#' @return The router.
#' @examples
#' list_cars <- function(req) {
#'   head(mtcars, as.integer(req$query$n %||% "10"))
#' }
#'
#' router() |>
#'   #' List cars
#'   #'
#'   #' @query n 2L # How many cars to return
#'   #' @returns head(mtcars, 2)
#'   route_get("/cars", list_cars) |>
#'   add_openapi("Cars")
#' @export
add_openapi <- function(
  router,
  title,
  version = "0.1.0",
  path = "/openapi.json",
  page = "/docs",
  layers = list(),
  ...
) {
  check_router(router)
  check_string(title)
  check_string(version)
  check_path(path)
  if (!is.null(page)) {
    check_path(page)
  }
  check_layers(layers)
  router$openapi <- list(
    title = title,
    path = path,
    page = page,
    layers = c(router$layers, layers),
    fields = merge_values(
      list(openapi = "3.1.0", info = list(title = title, version = version)),
      list2(...)
    )
  )
  router
}

# OpenAPI needs a description, so use the name of the status.
describe_response <- function(status, content = NULL) {
  name <- sub("^[0-9]+ ", "", status_text(as.integer(status)))
  c(list(description = name), if (!is.null(content)) list(content = content))
}

# The `content` of a body: its type, its schema, and the example.
describe_body <- function(x) {
  x <- as_response(x)
  type <- media_type(header_type(x$headers))
  about <- if (inherits(x$body, "doorbell_object") && is_json_type(type)) {
    list(schema = json_schema(x$body$object), example = x$body$object)
  } else if (is.character(x$body)) {
    list(
      schema = list(type = "string"),
      example = paste(x$body, collapse = "\n")
    )
  } else {
    empty_object
  }
  set_names(list(about), type)
}

# yyjsonr writes `list()` as an array.
empty_object <- set_names(list(), character())

# The schema of a path parameter with the type `int`, `dbl`, `chr` or `NA`.
param_schema <- function(type) {
  list(type = switch(type, int = "integer", dbl = "number", "string"))
}

# The JSON Schema of the JSON that doorbell writes for `x`.
json_schema <- function(x) {
  if (is.null(x)) {
    return(empty_object)
  }
  if (is.data.frame(x)) {
    row <- lapply(x[1, , drop = FALSE], \(column) column[[1]])
    return(list(type = "array", items = json_schema(row)))
  }
  if (is.list(x) && !is.null(names(x))) {
    return(list(type = "object", properties = lapply(x, json_schema)))
  }
  if (is.list(x) || length(x) != 1 || inherits(x, "AsIs")) {
    items <- if (length(x) > 0) json_schema(x[[1]]) else empty_object
    return(list(type = "array", items = items))
  }
  if (inherits(x, c("factor", "Date", "POSIXct"))) {
    return(list(type = "string"))
  }
  type <- switch(
    typeof(x),
    logical = "boolean",
    integer = "integer",
    double = "number",
    "string"
  )
  list(type = type)
}

# OpenAPI has no other methods, and none for a WebSocket.
openapi_methods <- c(
  "GET",
  "PUT",
  "POST",
  "DELETE",
  "OPTIONS",
  "HEAD",
  "PATCH",
  "TRACE"
)

# Turn add_openapi() and add_mcp() into routes, once every other route is known.
# Without `read`, skip the comments, because only the paths matter.
add_described_routes <- function(router, read = TRUE) {
  openapi <- router$openapi
  mcp <- router$mcp
  if (is.null(openapi) && is.null(mcp)) {
    return(router)
  }
  router[c("openapi", "mcp")] <- list(NULL)
  # Each of the two has the layers from above it.
  router$layers <- list()
  # sys.source() turns this off.
  local_options(keep.parse.data = TRUE)
  described <- which(vapply(
    router$routes,
    \(r) read && r$method %in% openapi_methods,
    NA
  ))
  routes <- router$routes[described]
  handlers <- unlist(lapply(routes, \(r) if (r$docs) r$name))
  paths <- empty_object
  tools <- new_environment(list(all = list()))
  tool_names <- character()
  # Every route call in the files, with the comment above it.
  verbs <- c(
    "route",
    paste0("route_", c("get", "post", "put", "patch", "delete"))
  )
  files <- unique(unlist(lapply(routes, \(r) r$written$files)))
  calls <- lapply(files, function(file) {
    if (is.environment(file)) {
      file <- file$original %||% file
    }
    lines <- if (is.environment(file) && !is.null(file$lines)) {
      strsplit(paste(file$lines, collapse = "\n"), "\n", fixed = TRUE)[[1]]
    } else {
      path <- if (is.environment(file)) {
        file.path(file$wd, file$filename)
      } else {
        file
      }
      if (file.exists(path)) readLines(path, warn = FALSE, encoding = "UTF-8")
    }
    # These would change the line numbers.
    lines <- sub("^#line ", "# line ", lines)
    code <- tryCatch(parse(text = lines, keep.source = TRUE), error = \(e) NULL)
    tokens <- utils::getParseData(code)
    if (is.null(tokens)) {
      return()
    }
    parents <- set_names(tokens$parent, tokens$id)
    here <- which(
      tokens$token == "SYMBOL_FUNCTION_CALL" & tokens$text %in% verbs
    )
    comment <- grepl("^\\s*#['*]", lines)
    lapply(here, function(i) {
      end <- tokens$line1[[i]] - 1L
      start <- end
      while (start > 0 && comment[[start]]) {
        start <- start - 1L
      }
      id <- parents[[as.character(tokens$parent[[i]])]]
      whole <- match(id, tokens$id)
      above <- utils::tail(which(nzchar(trimws(lines[seq_len(end)]))), 1)
      list(
        first = tokens$line1[[whole]],
        last = tokens$line2[[whole]],
        is_apart = length(above) > 0 && above < end && comment[[above]],
        # A call with the pipe placeholder can't be parsed alone.
        call = tryCatch(
          str2lang(utils::getParseText(tokens, id)),
          error = \(e) NULL
        ),
        text = sub("^\\s*#['*] ?", "", lines[seq_len(end - start) + start])
      )
    })
  })
  unread <- character()
  for (i in described) {
    r <- router$routes[[i]]
    docs <- list()
    tool <- NULL
    documented <- character()
    label <- paste(r$method, r$path)
    # In a pipe, the router isn't in the call that somebody wrote.
    found <- Filter(
      \(x) {
        identical(x$call, r$written$call) ||
          identical(x$call, r$written$call[-2])
      },
      unlist(calls[files %in% r$written$files], recursive = FALSE)
    )
    # The same code can be there twice. The line of a lambda tells them apart.
    line <- r$written$line
    near <- Filter(\(x) isTRUE(line >= x$first && line <= x$last), found)
    if (length(near) > 0) {
      found <- near
    }
    text <- unique(lapply(found, `[[`, "text"))
    if (length(text) == 0) {
      if (r$docs) {
        unread <- c(unread, label)
      }
    } else if (length(text) > 1) {
      cli::cli_abort(c(
        "Two routes for {.val {label}} have the same code and different comments.",
        i = "Give each handler its own name."
      ))
    } else {
      if (found[[1]]$is_apart) {
        cli::cli_warn(c(
          "doorbell ignores the comment above {.val {label}}.",
          i = "Remove the empty line between the comment and the route."
        ))
      }
      text <- text[[1]]
      tag <- cumsum(grepl("^\\s*@", text))
      about <- trimws(paste(text[tag == 0], collapse = "\n"))
      about <- strsplit(about, "\n\\s*\n")[[1]]
      if (length(about) > 0) {
        docs$summary <- gsub("\\s*\n\\s*", " ", about[[1]])
      }
      if (length(about) > 1) {
        docs$description <- paste(about[-1], collapse = "\n\n")
      }
      for (part in split(text[tag > 0], tag[tag > 0])) {
        part <- trimws(paste(part, collapse = "\n"))
        written <- part
        # The type in `@error("text/html") 404`.
        typed <- "^@([a-zA-Z]+)\\([\"']([^\"'/]+/[^\"']+)[\"']\\)"
        type <- NULL
        if (grepl(typed, part)) {
          type <- media_type(sub(paste0(typed, "(.|\n)*$"), "\\2", part))
          part <- sub(typed, "@\\1", part)
        }
        name <- sub("^@(\\S*)(.|\n)*$", "\\1", part)
        value <- trimws(substring(part, nchar(name) + 2))
        if (!is.null(type) && !name %in% c("body", "returns", "error")) {
          cli::cli_abort(c(
            "Can't use a content type in {.val {written}} above {.val {label}}.",
            i = "Only {.val @body}, {.val @returns} and {.val @error} have one."
          ))
        }
        if (name == "tag") {
          docs$tags <- c(docs$tags, list(value))
          next
        }
        if (name == "tool") {
          tool <- if (nzchar(value)) value else r$name %||% ""
          next
        }
        if (
          !name %in%
            c(
              "param",
              "query",
              "body",
              "returns",
              "error",
              "deprecated",
              "operationId",
              "externalDocs",
              "security",
              "servers",
              "callbacks"
            ) &&
            !startsWith(name, "x-")
        ) {
          cli::cli_abort("Unknown tag {.val @{name}} above {.val {label}}.")
        }
        key <- NULL
        if (name == "returns" && !grepl("^[0-9]{3}(\\s|$)", value)) {
          key <- "200"
        } else if (name %in% c("param", "query", "returns", "error")) {
          key <- sub("^(\\S*)(.|\n)*$", "\\1", value)
          value <- substring(value, nchar(key) + 1)
          ok <- switch(
            name,
            param = key %in% path_params(r$path),
            query = grepl("^[^:*=#\"]+$", key),
            returns = grepl("^[1-3][0-9][0-9]$", key),
            error = grepl("^[45][0-9][0-9]$", key)
          )
          if (!ok) {
            cli::cli_abort(c(
              "Can't use {.val {key}} in {.val @{name}} above {.val {label}}.",
              i = switch(
                name,
                param = "Name a parameter in the path. For the query string, use {.val @query}.",
                query = "Write a name and an example, as in {.val @query n 10L}.",
                returns = "For a status from 400, use {.val @error}.",
                error = "Write a status from 400 to 599, as in {.val @error 404}."
              )
            ))
          }
        }
        # The example is R code, and an R comment after it describes it.
        code <- tryCatch(
          parse(text = value, keep.source = TRUE),
          error = \(e) NULL
        )
        if (is.null(code) || length(code) > 1) {
          cli::cli_abort(c(
            "Can't read {.val {written}} above {.val {label}}.",
            i = "Write one R value. Put text after {.code #}."
          ))
        }
        tokens <- utils::getParseData(code)
        note <- tokens$text[tokens$token == "COMMENT"]
        note <- paste(sub("^#+\\s*", "", note), collapse = " ")
        note <- if (nzchar(note)) list(description = note)
        example <- if (length(code) > 0) {
          tryCatch(
            eval(code[[1]], new_environment(parent = r$written$env)),
            error = \(e) {
              cli::cli_abort(
                "Can't run {.val {written}} above {.val {label}}.",
                parent = e
              )
            }
          )
        }
        if (name == "param") {
          param_type <- path_types(r$path)[[key]]
          fits <- is.na(param_type) ||
            is.null(example) ||
            switch(
              param_type,
              int = is.numeric(example) &&
                length(example) == 1 &&
                example %in% trunc(example),
              dbl = is.numeric(example) && length(example) == 1,
              chr = is_string(example)
            )
          if (!fits) {
            cli::cli_abort(c(
              "The example in {.val {written}} above {.val {label}} doesn't fit the path.",
              i = "The type of {.val {key}} is {.val {param_type}}."
            ))
          }
        }
        if (name %in% c("param", "query")) {
          docs$parameters <- c(
            docs$parameters,
            list(c(
              list(name = key, `in` = if (name == "param") "path" else "query"),
              if (name == "param") list(required = TRUE),
              note,
              list(
                schema = if (name == "param" && !is.na(param_type)) {
                  param_schema(param_type)
                } else {
                  json_schema(example)
                }
              ),
              if (!is.null(example)) list(example = example)
            ))
          )
          if (name == "param") {
            documented <- c(documented, key)
          }
        } else if (name %in% c("body", "returns", "error")) {
          if (
            is.null(type) &&
              name == "returns" &&
              !is.null(example) &&
              !is_response(example)
          ) {
            type <- if (!is.null(r$sends)) media_type(r$sends)
          }
          content <- if (is.null(type)) {
            if (!is.null(example)) describe_body(example)
          } else if (is.null(example)) {
            set_names(list(empty_object), type)
          } else {
            describe_body(response(example, content_type = type))
          }
          # Another line for the same body or status adds a type.
          old <- if (name == "body") {
            docs$requestBody
          } else {
            docs$responses[[key]] %||% describe_response(key)
          }
          content <- merge_values(old$content, content)
          about <- merge_values(
            old,
            c(note, if (length(content) > 0) list(content = content))
          )
          if (name == "body") {
            docs$requestBody <- about
          } else {
            docs$responses[[key]] <- about
          }
        } else {
          docs[[name]] <- if (length(code) > 0) example else TRUE
        }
      }
    }
    # What the route says about itself, then what the comment above it says.
    type <- switch(
      r$type,
      channel = "text/event-stream",
      fixed = header_type(r$handler$headers),
      handler = r$sends
    )
    # The value of a fixed response stays out, because `layers` may protect it.
    content <- if (!is.null(type)) {
      set_names(list(empty_object), media_type(type))
    }
    status <- if (r$type == "fixed") r$handler$status else 200L
    known <- list(
      summary = if (!is.null(r$name)) {
        words <- gsub("[_.]+", " ", r$name)
        sprintf("%s%s", toupper(substr(words, 1, 1)), substring(words, 2))
      },
      tags = as.list(r$tag),
      responses = if (r$type != "handler" || !is.null(type)) {
        set_names(list(describe_response(status, content)), status)
      }
    )
    operation <- merge_values(known[lengths(known) > 0], docs)
    parameters <- c(
      lapply(setdiff(path_params(r$path), documented), \(name) {
        list(
          name = name,
          `in` = "path",
          required = TRUE,
          schema = param_schema(path_types(r$path)[[name]])
        )
      }),
      operation$parameters
    )
    if (length(parameters) > 0) {
      operation$parameters <- parameters
    }
    if (!is.null(tool)) {
      if (!grepl("^[A-Za-z0-9_.-]{1,128}$", tool)) {
        cli::cli_abort(c(
          "{.val @tool} above {.val {label}} needs a name.",
          i = "Use a named function as the handler, or write a name of letters, digits, {.val _}, {.val -} and {.val .}, as in {.val @tool list_cars}."
        ))
      }
      if (tool %in% tool_names) {
        cli::cli_abort(c(
          "Two routes have the tool name {.val {tool}}.",
          i = "Write another name, as in {.val @tool {tool}_2}."
        ))
      }
      tool_names <- c(tool_names, tool)
      if (
        r$type == "channel" || inherits(r$handler, "doorbell_stream_request")
      ) {
        cli::cli_abort("The stream {.val {label}} can't be a tool.")
      }
      # Where each argument goes in the request, and its schema.
      arguments <- lapply(operation$parameters, \(p) {
        list(
          name = p$name,
          place = p$`in`,
          is_required = isTRUE(p$required),
          schema = c(
            p$schema,
            if (!is.null(p$description)) list(description = p$description),
            if (!is.null(p$example)) list(examples = list(p$example))
          )
        )
      })
      body <- operation$requestBody
      content <- body$content$`application/json` %||% body$content[[1]]
      fields <- content$schema$properties
      if (length(fields) > 0) {
        arguments <- c(
          arguments,
          lapply(names(fields), \(name) {
            list(
              name = name,
              place = "field",
              # A `PATCH` request has only the fields that change.
              is_required = r$method != "PATCH",
              schema = c(
                fields[[name]],
                list(examples = list(content$example[[name]]))
              )
            )
          })
        )
      } else if (!is.null(body)) {
        schema <- c(
          content$schema,
          if (!is.null(body$description)) list(description = body$description)
        )
        arguments <- c(
          arguments,
          list(list(
            name = "body",
            place = "body",
            is_required = TRUE,
            schema = if (length(schema) > 0) schema else empty_object
          ))
        )
      }
      argument_names <- vapply(arguments, `[[`, "", "name")
      twice <- unique(argument_names[duplicated(argument_names)])
      if (length(twice) > 0) {
        cli::cli_abort(
          "The tool {.val {tool}} has more than one argument {.arg {twice}}."
        )
      }
      is_required <- vapply(arguments, `[[`, NA, "is_required")
      schemas <- set_names(lapply(arguments, `[[`, "schema"), argument_names)
      about <- c(operation$summary, operation$description)
      router$routes[[i]]$tool <- list(
        tools = tools,
        # How many layers from add_layer() the endpoint has too.
        n_shared = {
          n <- min(length(r$layers), length(mcp$layers))
          same <- mapply(
            identical,
            r$layers[seq_len(n)],
            mcp$layers[seq_len(n)]
          )
          sum(cumprod(as.logical(same)))
        },
        places = set_names(
          vapply(arguments, `[[`, "", "place"),
          argument_names
        ),
        about = c(
          list(name = tool),
          if (length(about) > 0) {
            list(description = paste(about, collapse = "\n\n"))
          },
          list(
            inputSchema = list(
              type = "object",
              properties = if (length(schemas) > 0) schemas else empty_object,
              required = I(argument_names[is_required])
            ),
            annotations = list(readOnlyHint = r$method %in% c("GET", "HEAD"))
          )
        )
      )
    }
    if (!r$docs) {
      next
    }
    # An empty list would be an array.
    if (length(operation) == 0) {
      operation <- empty_object
    }
    # An `operationId` must be unique.
    if (sum(handlers == r$name) == 1) {
      operation <- merge_values(list(operationId = r$name), operation)
    }
    path <- gsub("{*", "{", untyped_path(r$path), fixed = TRUE)
    paths[[path]][[tolower(r$method)]] <- operation
  }
  if (length(unread) > 0) {
    cli::cli_warn(c(
      "Can't find the code of {length(unread)} route{?s}, so doorbell ignores {?its/their} comments: {.val {unread}}.",
      i = "In a script, write {.code options(keep.source = TRUE)} on the first line.",
      i = "In a package, write {.code KeepSource: yes} in {.file DESCRIPTION}.",
      i = "In the console, save the code to a file and run it with {.fn source}."
    ))
  }
  if (!is.null(mcp)) {
    allowed <- router$cors$origins
    # Only browsers send `Origin`, and any website can reach a local server.
    refuse_websites <- function(req) {
      origin <- req$header("origin")
      if (!is.null(origin) && !any(c("*", origin) %in% allowed)) {
        response("Forbidden\n", status = 403L)
      }
    }
    router <- route_post(
      router,
      mcp$path,
      mcp$new_handler(tools),
      layers = c(list(refuse_websites), mcp$layers),
      docs = FALSE
    )
    router$routes[[length(router$routes)]]$is_mcp <- TRUE
  }
  if (is.null(openapi)) {
    return(router)
  }
  document <- c(openapi$fields, list(paths = paths))
  json <- rawToChar(write_json(document))
  Encoding(json) <- "UTF-8"
  router <- route_get(
    router,
    openapi$path,
    response(json, content_type = "application/json"),
    layers = openapi$layers,
    docs = FALSE
  )
  if (is.null(openapi$page)) {
    return(router)
  }
  # The document is in the page, which adds the address it was opened at. So both
  # work behind a proxy that puts the app under another path.
  title <- gsub("&", "&amp;", openapi$title, fixed = TRUE)
  title <- gsub("<", "&lt;", title, fixed = TRUE)
  # Text such as `</script>` would end the script early.
  json <- gsub("<", "\\u003c", json, fixed = TRUE)
  page <- paste0(
    '<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>',
    title,
    '</title>
</head>
<body>
  <div id="docs"></div>
  <script crossorigin="anonymous" integrity="',
    scalar_hash,
    '" src="https://cdn.jsdelivr.net/npm/@scalar/api-reference@',
    scalar_version,
    '/dist/browser/standalone.js"></script>
  <script>
    const api = ',
    json,
    ';
    const root = location.pathname.slice(0, -',
    nchar(encodeURI(openapi$page)),
    ');
    api.servers ??= [{ url: location.origin + root }];
    Scalar.createApiReference("#docs", {
      content: api,
      agent: { disabled: true },
      showDeveloperTools: "never",
      hideOpenInAiLinks: true,
      hideClientButton: true,
      defaultHttpClient: { targetKey: "r", clientKey: "httr2" }
    });
  </script>
</body>
</html>'
  )
  route_get(
    router,
    openapi$page,
    response(page, content_type = "text/html"),
    layers = openapi$layers,
    docs = FALSE
  )
}

scalar_version <- "1.89.0"
scalar_hash <- "sha384-xe2T/vWpnA8/GyHv6E94/qAF/Ajwj9UzVI2Q5fRon0voFzu5RRIIc+3+XDsFp5zB"
