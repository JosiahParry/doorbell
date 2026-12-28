# mcp.R

Tools for language models, next to the other routes of an app. Each route with `@tool` in the comment above it is also a tool at /mcp, an endpoint for the Model Context Protocol (MCP).

```r
# Tools for language models, next to the other routes of an app. Each route with
# `@tool` in the comment above it is also a tool at /mcp, an endpoint for the Model
# Context Protocol (MCP).
#
#   Rscript -e 'source(system.file("examples/mcp.R", package = "doorbell"))'
#
# Give an MCP client the URL http://127.0.0.1:8080/mcp and the header
# `Authorization: Bearer secret`. Or use curl:
#
#   curl localhost:8080/mcp -H 'authorization: Bearer secret' \
#     -H 'content-type: application/json' \
#     -d '{"jsonrpc": "2.0", "id": 1, "method": "tools/list"}'

library(doorbell)

# A model chooses the arguments, so check them. It can read the message, and try
# again.
find_cars <- function(req) {
  min_mpg <- suppressWarnings(as.numeric(req$params$min_mpg))
  if (is.na(min_mpg)) {
    abort_request(400L, "`min_mpg` must be a number")
  }
  cars <- rownames(mtcars)[mtcars$mpg >= min_mpg]
  if (length(cars) == 0) "No car does that." else paste(cars, collapse = "\n")
}

count_cars <- function() as.character(nrow(mtcars))

token <- Sys.getenv("MCP_TOKEN", "secret")

check_token <- function(req) {
  if (!identical(req$header("authorization"), paste("Bearer", token))) {
    response(list(error = "Unauthorized"), status = 401L)
  }
}

app <- router() |>
  route_get("/", "The tools are at /mcp.\n") |>
  route_get("/cars", \() mtcars) |>
  #' Find cars that go far on a gallon of fuel
  #'
  #' @param min_mpg 30 # The fewest miles per gallon
  #' @tool
  route_get("/cars/above/{min_mpg}", find_cars) |>
  #' Count the cars
  #'
  #' @tool
  route_get("/cars/count", count_cars) |>
  add_mcp("Cars", version = "1.0.0", layers = list(check_token))

serve(app, port = 8080)
```

