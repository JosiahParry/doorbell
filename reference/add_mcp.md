# Offer routes as tools for language models

`add_mcp()` adds an endpoint for the Model Context Protocol (MCP). A client such
as an AI assistant can list the tools of your app there, and call them.

## Usage

``` r
add_mcp(router, title, version = "0.1.0", path = "/mcp", layers = list())
```

## Arguments

|           |                                                            |
|-----------|------------------------------------------------------------|
| `router`  | A [`router()`](router.md).                               |
| `title`   | String. The name of the server.                            |
| `version` | String. The version of the server.                         |
| `path`    | String. Where to serve the tools.                          |
| `layers`  | List of functions that run before every request to `path`. |

## Details

Write `⁠@tool⁠` in the comment above a [`route()`](route.md) to make it a tool. The other
tags are the same as for [`add_openapi()`](add_openapi.md), which you can also use, but don't
need:

- The name of the tool is the name of the handler. For a function without a
  name, write one, as in `⁠@tool find_car⁠`.

- The text is the description. A model reads it to decide when to call the tool.

- `⁠@param⁠`, `⁠@query⁠` and `⁠@body⁠` are the arguments. Each field of a `⁠@body⁠` list is
  one argument. Query parameters are optional, and so are the fields of a `PATCH`
  route.

For each call, doorbell runs the layers of the endpoint, then those of the route,
then the handler. A layer from [`add_layer()`](add_layer.md) that applies to both runs once. `req`
has the path, query and body from the arguments, and the headers and cookies that
the client sent to the endpoint. So a layer that checks a token also protects the
tool.

The client gets the text, JSON, or image that the route sends. For a status of 400
or higher, it gets an error. It never sees the message of an R error, so use
[`abort_request()`](abort_request.md) to tell a model what to change.

Event channels, [`stream_request()`](stream_request.md) and WebSockets can't be tools, and a tool can't
return a stream.

## Value

The router.

## Who can call the tools

Anyone who can reach the endpoint can call a tool without layers. Use `layers` to
check a token for the whole endpoint.

Web pages can also send requests to `⁠127.0.0.1⁠`. The endpoint refuses requests
from a browser, unless [`allow_cors()`](allow_cors.md) allows the site.

## Examples

``` r
find_cars <- function(req) {
  mpg <- suppressWarnings(as.numeric(req$query$mpg %||% "0"))
  if (is.na(mpg)) {
    abort_request(400L, "`mpg` must be a number")
  }
  mtcars[mtcars$mpg >= mpg, ]
}

router() |>
  #' Find cars that go far on a gallon of fuel
  #'
  #' @query mpg 30 # The fewest miles per gallon
  #' @tool
  route_get("/cars", find_cars) |>
  add_mcp("Cars")
```
