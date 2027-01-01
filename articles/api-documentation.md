# API documentation

Publish a page and an OpenAPI document that describe your routes.

```r
library(doorbell)

list_cars <- function(req) {
  head(mtcars, as.integer(req$query$n %||% "10"))
}

add_car <- function(req) {
  response(req$body, status = 201L)
}

app <- router() |>
  #' List cars
  #'
  #' The first cars in the data.
  #'
  #' @query n 2L # How many cars to return
  #' @returns head(mtcars, 1)
  route_get("/cars", list_cars) |>
  #' Add a car
  #'
  #' @body list(name = "Fiat 128", mpg = 32.4)
  #' @returns 201 list(name = "Fiat 128", mpg = 32.4)
  route_post("/cars", add_car) |>
  route_get("/health", "ok", docs = FALSE) |>
  add_openapi("Cars", version = "1.0.0")

serve(app, port = 8080)
```

Open `http://127.0.0.1:8080/docs` to read about the routes and try them.
The OpenAPI document is at `/openapi.json`:

```sh
curl -s localhost:8080/openapi.json | grep -o '"summary":"[^"]*"'
#> "summary":"List cars"
#> "summary":"Add a car"
```

Use the document to create clients, tests, and forms with [OpenAPI](https://www.openapis.org) tools.

## What is listed automatically

Call `add_openapi()` to list every route with its method, path, and path parameters.
Without a comment, the summary is the name of the handler, such as `List cars` for `list_cars`.

Use `docs = FALSE` to leave out a route.
Clients can still call it.

## Describe the rest in comments

Write a comment that starts with `#'` directly above a route.
Write the summary in the first paragraph, then the description, then the tags:

| Tag | Example |
| --- | --- |
| Path parameter | `@param id 7L # The number of the car` |
| Query parameter | `@query n 10L # How many cars to return` |
| Body the client sends | `@body list(name = "Fiat 128")` |
| Response | `@returns head(mtcars, 1)` |
| Response with another status | `@returns 201 list(name = "Fiat 128")` |
| Error | `@error 404 list(error = "No such car") # No car has this name` |
| Group | `@tag Cars` |

Write each value as an example in R code.
The type is that of the example: `1L` is an integer, `1` is a number, and a data frame is an array of objects.
Describe the value after `#`.

Lists and data frames are JSON, and strings are plain text.
Write any other content type in parentheses, with or without an example:

```r
#' @returns("image/png")
#' @error 404 list(error = "No such car")
#' @error("text/html") 404
```

Here, clients can get the 404 as JSON or as a page.

Save the app in a file, because comments on routes that you paste into the console are ignored.

Requests aren't checked against the description.
Check them in your handler.
See [Routing and requests](routing.md) for how.

## Offer routes to language models

Add `@tool` to a comment, and call `add_mcp()`.
People can then call the route as a tool from a Model Context Protocol (MCP) client, such as an AI assistant:

```r
find_car <- function(req) {
  id <- req$params$id
  if (!id %in% rownames(mtcars)) {
    abort_request(404L, "No such car")
  }
  as.list(mtcars[id, ])
}

app <- router() |>
  #' Get one car
  #'
  #' @param id "Fiat 128" # The name of the car
  #' @tool
  route_get("/cars/{id}", find_car, layers = list(signed_in_only)) |>
  add_mcp("Cars")
```

Connect the client to `http://127.0.0.1:8080/mcp`.
The tool is `find_car`, with the argument `id`.

The layers of a route also apply to the tool.
Without layers, anybody who can connect to the endpoint can call it.
To check a token for all tools, use the `layers` argument of `add_mcp()`.

## Private documentation

Use the `layers` argument of `add_openapi()` to choose who can read the page and the document:

```r
router() |>
  add_sessions() |>
  route_get("/cars", list_cars, layers = list(signed_in_only)) |>
  add_openapi("Cars", layers = list(signed_in_only))
```

`signed_in_only()` is the layer from [Sessions and sign-in](sessions.md).

You need an internet connection to open the page.
Use `page = NULL` to serve the document alone.
