#' Document an API
#'
#' `add_openapi()` serves an OpenAPI 3.1 document that describes the routes, and
#' a page to read it, made with [Scalar](https://scalar.com). doorbell writes
#' both when the server starts, so they include routes you add later and never
#' call R.
#'
#' The document contains the method, the path and the path parameters of every
#' [route()]. The summary is the name of the handler: `list_tasks` is "List
#' tasks". Add the rest with [describe_route()]. Files, WebSockets and
#' [route_fallback()] aren't in it. Use `docs = FALSE` to leave out a route.
#'
#' The page loads Scalar from the internet. The document doesn't.
#'
#' @inheritParams route
#' @param title String. The name of the API.
#' @param version String. The version of the API.
#' @param path String. Where to serve the document.
#' @param page String. Where to serve the page, or `NULL` for no page.
#' @param layers List of functions that run before both, such as a check that
#'   somebody is signed in.
#' @param ... Other fields of the document, such as `servers`.
#' @return The router.
#' @examples
#' router() |>
#'   route_get("/cars", \() mtcars) |>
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
    layers = layers,
    fields = merge_values(
      list(openapi = "3.1.0", info = list(title = title, version = version)),
      list2(...)
    )
  )
  router
}

#' Describe a route
#'
#' Pass the result to `docs` in [route()]. It only changes what [add_openapi()]
#' shows. doorbell doesn't check requests or responses against it.
#'
#' Write `query`, `body` and `responses` as examples. They are in the document, and
#' set the types: `1L` is an integer, `1` is a number, and a data frame is an array
#' of objects.
#'
#' @param summary String. A few words. By default, the name of the handler.
#' @param description String. More text, in Markdown.
#' @param query Named list. An example value for each query parameter.
#' @param body An example of `req$body`.
#' @param responses Named list. An example for each status, such as
#'   `list("200" = mtcars)`. Each is what a handler can return.
#' @param tags Character vector. The groups to show the route in. By default,
#'   the path from [nest_router()].
#' @param ... Other fields of an OpenAPI operation, such as `deprecated`.
#' @return A description, for `docs` in [route()].
#' @examples
#' router() |>
#'   route_get(
#'     "/cars",
#'     \(req) head(mtcars, as.integer(req$query$n %||% "2")),
#'     docs = describe_route(
#'       "List cars",
#'       query = list(n = 2L),
#'       responses = list("200" = head(mtcars, 2))
#'     )
#'   ) |>
#'   add_openapi("Cars")
#' @export
describe_route <- function(
  summary = NULL,
  description = NULL,
  query = list(),
  body = NULL,
  responses = list(),
  tags = NULL,
  ...
) {
  check_string(summary, allow_null = TRUE)
  check_string(description, allow_null = TRUE)
  check_character(tags, allow_null = TRUE)
  check_examples(query)
  check_examples(responses)
  if (!all(grepl("^[1-5][0-9][0-9]$", names(responses)))) {
    cli::cli_abort(
      "Name each value in {.arg responses} with a status, as in {.val 200}."
    )
  }
  fields <- list(
    summary = summary,
    description = description,
    tags = as.list(tags),
    parameters = unname(Map(
      \(name, x) {
        list(name = name, `in` = "query", schema = json_schema(x), example = x)
      },
      names(query),
      query
    )),
    requestBody = if (!is.null(body)) list(content = describe_body(body)),
    responses = Map(
      \(status, x) describe_response(status, if (!is.null(x)) describe_body(x)),
      names(responses),
      responses
    )
  )
  structure(
    c(fields[lengths(fields) > 0], list2(...)),
    class = "doorbell_docs"
  )
}

check_examples <- function(x, arg = caller_arg(x), call = caller_env()) {
  if (!is.list(x) || (length(x) > 0 && !is_named(x))) {
    cli::cli_abort("{.arg {arg}} must be a named list.", call = call)
  }
}

check_docs <- function(x, call = caller_env()) {
  if (!is.null(x) && !isFALSE(x) && !inherits(x, "doorbell_docs")) {
    cli::cli_abort(
      "{.arg docs} must be {.fn describe_route} or {.val {FALSE}}.",
      call = call
    )
  }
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

openapi_paths <- function(routes) {
  routes <- Filter(
    \(r) r$method %in% openapi_methods && !isFALSE(r$docs),
    routes
  )
  handlers <- unlist(lapply(routes, `[[`, "name"))
  paths <- empty_object
  for (r in routes) {
    operation <- openapi_operation(r)
    # An `operationId` must be unique.
    if (sum(handlers == r$name) == 1) {
      operation <- merge_values(list(operationId = r$name), operation)
    }
    path <- gsub("{*", "{", r$path, fixed = TRUE)
    paths[[path]][[tolower(r$method)]] <- operation
  }
  paths
}

# What the route says about itself, then what describe_route() says.
openapi_operation <- function(r) {
  type <- switch(
    r$type,
    channel = "text/event-stream",
    fixed = header_type(r$handler$headers)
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
    responses = if (r$type != "handler") {
      set_names(list(describe_response(status, content)), status)
    }
  )
  operation <- merge_values(known[lengths(known) > 0], unclass(r$docs))
  parameters <- c(
    lapply(path_params(r$path), \(name) {
      list(
        name = name,
        `in` = "path",
        required = TRUE,
        schema = list(type = "string")
      )
    }),
    operation$parameters
  )
  if (length(parameters) > 0) {
    operation$parameters <- parameters
  }
  # An empty list would be an array.
  if (length(operation) > 0) operation else empty_object
}

# Turn add_openapi() into two fixed responses, once every route is known.
add_openapi_routes <- function(router) {
  openapi <- router$openapi
  if (is.null(openapi)) {
    return(router)
  }
  document <- c(openapi$fields, list(paths = openapi_paths(router$routes)))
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
  route_get(
    router,
    openapi$page,
    response(
      scalar_page(openapi$title, json, openapi$page),
      content_type = "text/html"
    ),
    layers = openapi$layers,
    docs = FALSE
  )
}

scalar_version <- "1.89.0"
scalar_hash <- "sha384-xe2T/vWpnA8/GyHv6E94/qAF/Ajwj9UzVI2Q5fRon0voFzu5RRIIc+3+XDsFp5zB"

# The document is in the page, which adds the address it was opened at. So both
# work behind a proxy that puts the app under another path.
scalar_page <- function(title, json, path) {
  title <- gsub("&", "&amp;", title, fixed = TRUE)
  title <- gsub("<", "&lt;", title, fixed = TRUE)
  # Text such as `</script>` would end the script early.
  json <- gsub("<", "\\u003c", json, fixed = TRUE)
  paste0(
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
    nchar(encodeURI(path)),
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
}
