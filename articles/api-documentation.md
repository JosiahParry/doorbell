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
The same description, for programs, is at `/openapi.json`:

```sh
curl -s localhost:8080/openapi.json | grep -o '"summary":"[^"]*"'
#> "summary":"List cars"
#> "summary":"Add a car"
```

[OpenAPI](https://www.openapis.org) is a standard format.
You can use other tools to create clients, tests, and forms from it.

## What is listed automatically

`add_openapi()` lists every route with its method, path, and path parameters.
Without a comment, the summary of a route is the name of its handler, so `list_cars` is shown as `List cars`.

Use `docs = FALSE` to leave a route out of the documentation.
Clients can still call it.

## Describe the rest in comments

Write a comment that starts with `#'` directly above a route.
The first paragraph is the summary, and the rest is the description.
Then come the tags:

| Tag | Example |
| --- | --- |
| Path parameter | `@param id 7L # The number of the car` |
| Query parameter | `@query n 10L # How many cars to return` |
| Body the client sends | `@body list(name = "Fiat 128")` |
| Response | `@returns head(mtcars, 1)` |
| Response with another status | `@returns 201 list(name = "Fiat 128")` |
| Error | `@error 404 list(error = "No such car") # No car has this name` |
| Group | `@tag Cars` |

Write each value as an example in R code, which also sets the type: `1L` is an integer, `1` is a number, and a data frame is an array of objects.
Text after `#` describes the value.

Lists and data frames are JSON, and strings are plain text.
For another content type, write it in parentheses, with or without an example:

```r
#' @returns("image/png")
#' @error 404 list(error = "No such car")
#' @error("text/html") 404
```

Here, the client can get the 404 as JSON or as a page.

doorbell reads the comments from your file when the server starts.
If you paste a route into the console, you may get a warning that doorbell ignores its comment.

You still have to check requests in your handler, because doorbell doesn't compare them with the description.
See [Routing and requests](routing.md) for how.

## Offer routes to language models

Add `@tool` to a comment, and call `add_mcp()`.
A client for the Model Context Protocol (MCP), such as an AI assistant, can then call the route as a tool:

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

Give the client the address `http://127.0.0.1:8080/mcp`.
It sees a tool with the name `find_car` and the argument `id`.

The layers of a route also run when a client calls the tool.
A tool without layers is open to everyone who can reach the endpoint.
To check a token for all tools, use the `layers` argument of `add_mcp()`.

## Private documentation

Use the `layers` argument of `add_openapi()` to check who can read the page and the document:

```r
router() |>
  add_sessions() |>
  route_get("/cars", list_cars, layers = list(signed_in_only)) |>
  add_openapi("Cars", layers = list(signed_in_only))
```

`signed_in_only()` is the layer from [Sessions and sign-in](sessions.md).

The page loads its script from the internet.
Use `page = NULL` to serve the document alone.
