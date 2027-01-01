# Offer routes as tools for language models

Use `add_mcp()` to add an endpoint for the Model Context Protocol (MCP). You can
then list and call the tools of your app from a client such as an AI assistant.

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
tags are the same as for [`add_openapi()`](add_openapi.md), which you don't need for this:

- The name of the tool is the name of the handler. For a function without a
  name, write one, as in `⁠@tool find_car⁠`.

- The text is the description. Write in it when to use the tool.

- `⁠@param⁠`, `⁠@query⁠` and `⁠@body⁠` are the arguments. Each field of a `⁠@body⁠` list is
  one argument. Query parameters are optional, and so are the fields of a `PATCH`
  route.

For each call, the layers of the endpoint are run first, then those of the route,
then the handler. A layer from [`add_layer()`](add_layer.md) that applies to both is run once.
`req` has the path, query and body from the arguments, and the headers and cookies
of the request to the endpoint. So a tool is protected by the layer that checks a
token for its route.

The result is the text, JSON, or image that you return, or an error for a status
of 400 or higher. The message of an R error isn't sent, so use [`abort_request()`](abort_request.md)
to tell a model what to change.

Event channels, [`stream_request()`](stream_request.md) and WebSockets can't be tools, and you can't
return a stream from a tool.

## Value

The router.

## Who can call the tools

Anyone who can connect to the endpoint can call a tool without layers. Use
`layers` to check a token for the whole endpoint.

Requests from a browser are refused, even to `⁠127.0.0.1⁠`, unless you allow the
site with [`allow_cors()`](allow_cors.md).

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
