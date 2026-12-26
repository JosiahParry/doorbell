# mcp.R

Tools for language models, next to the other routes of an app. This is an endpoint for the Model Context Protocol (MCP). It supports the 2026-07-28 version, and 2025-11-25 for clients that begin with `initialize`.

```r
# Tools for language models, next to the other routes of an app. This is an
# endpoint for the Model Context Protocol (MCP). It supports the 2026-07-28
# version, and 2025-11-25 for clients that begin with `initialize`.
#
#   Rscript -e 'source(system.file("examples/mcp.R", package = "doorbell"))'
#
# Give an MCP client the URL http://127.0.0.1:8080/mcp and the header
# `Authorization: Bearer secret`. Or use curl:
#
#   curl localhost:8080/mcp -H 'authorization: Bearer secret' \
#     -H 'content-type: application/json' \
#     -d '{"jsonrpc": "2.0", "id": 1, "method": "tools/list"}'
#
# The package: install.packages("ellmer").

library(doorbell)
library(ellmer)

# The tools -------------------------------------------------------------------

# A model chooses the arguments, so check them.
find_cars <- function(min_mpg) {
  if (!is.numeric(min_mpg) || length(min_mpg) != 1) {
    stop("`min_mpg` must be a number")
  }
  cars <- rownames(mtcars)[mtcars$mpg >= min_mpg]
  if (length(cars) == 0) "No car does that." else paste(cars, collapse = "\n")
}

count_cars <- function() nrow(mtcars)

tools <- list(
  find_cars = tool(
    find_cars,
    name = "find_cars",
    description = "Find cars that go far on a gallon of fuel.",
    arguments = list(min_mpg = type_number("The fewest miles per gallon."))
  ),
  count_cars = tool(
    count_cars,
    name = "count_cars",
    description = "Count the cars."
  )
)

# The protocol ----------------------------------------------------------------

server <- list(name = "Cars", version = "1.0.0")
versions <- c("2026-07-28", "2025-11-25")
# yyjsonr writes this as `{}`, and `list()` as `[]`.
empty <- setNames(list(), character())

# For arguments that are strings, numbers, or logical values.
describe_tool <- function(tool) {
  arguments <- lapply(tool@arguments@properties, \(argument) {
    list(type = argument@type, description = argument@description)
  })
  list(
    name = tool@name,
    description = tool@description,
    inputSchema = list(
      type = "object",
      properties = if (length(arguments) > 0) arguments else empty,
      required = I(as.character(names(arguments)))
    )
  )
}

# If a tool fails, send the reason to the model, so that it can try again.
call_tool <- function(params) {
  send <- function(text, is_error) {
    text <- list(type = "text", text = as.character(text))
    list(content = list(text), isError = is_error)
  }
  tryCatch(
    send(do.call(tools[[params$name]], as.list(params$arguments)), FALSE),
    error = \(e) send(conditionMessage(e), TRUE)
  )
}

send_error <- function(id, code, message, status = 400L, ...) {
  error <- list(code = code, message = message, ...)
  response(list(jsonrpc = "2.0", id = id, error = error), status = status)
}

answer_mcp <- function(req) {
  message <- req$body
  if (!is.list(message) || !rlang::is_string(message$method)) {
    abort_request(400L)
  }
  id <- message$id
  method <- message$method
  params <- message$params
  # A message without an id is a notification, so send no answer.
  if (is.null(id)) {
    return(response(status = 202L))
  }

  version <- req$header("mcp-protocol-version") %||% versions[[2]]
  if (!version %in% versions) {
    data <- list(supported = versions, requested = version)
    return(send_error(id, -32022L, "Unsupported version", data = data))
  }
  # Clients of the newest version repeat these in headers. They have to match.
  is_new <- version == versions[[1]]
  in_body <- c(
    params$`_meta`$`io.modelcontextprotocol/protocolVersion`,
    method,
    if (method == "tools/call") params$name
  )
  in_headers <- c(version, req$header("mcp-method"), req$header("mcp-name"))
  if (is_new && !identical(in_body, in_headers)) {
    return(send_error(id, -32020L, "The headers don't match the body"))
  }
  if (method == "tools/call" && !isTRUE(params$name %in% names(tools))) {
    return(send_error(id, -32602L, "Unknown tool", status = 200L))
  }

  about <- list(capabilities = list(tools = empty), serverInfo = server)
  result <- switch(
    method,
    initialize = c(protocolVersion = versions[[2]], about),
    ping = empty,
    `server/discover` = c(list(supportedVersions = versions), about),
    `tools/list` = list(tools = unname(lapply(tools, describe_tool))),
    `tools/call` = call_tool(params)
  )
  if (is.null(result)) {
    status <- if (is_new) 404L else 200L
    return(send_error(id, -32601L, "Method not found", status))
  }
  if (is_new) {
    result$resultType <- "complete"
    if (method != "tools/call") {
      # A client may keep the answer for a minute.
      result <- c(result, ttlMs = 60000L, cacheScope = "private")
    }
  }
  list(jsonrpc = "2.0", id = id, result = result)
}

# The app ---------------------------------------------------------------------

token <- Sys.getenv("MCP_TOKEN", "secret")

check_token <- function(req) {
  if (!identical(req$header("authorization"), paste("Bearer", token))) {
    response(list(error = "Unauthorized"), status = 401L)
  }
}

# Browsers send `Origin`. Reject those requests, because these tools aren't for
# websites.
refuse_websites <- function(req) {
  if (!is.null(req$header("origin"))) response("Forbidden\n", status = 403L)
}

app <- router() |>
  route_get("/", "The tools are at /mcp.\n") |>
  route_get("/cars", \() mtcars) |>
  route_post(
    "/mcp",
    answer_mcp,
    layers = list(refuse_websites, check_token),
    docs = FALSE
  )

serve(app, port = 8080)
```

