# Add a route

Use `route_get()`, `route_post()`, `route_put()`, `route_patch()` and
`route_delete()` for one method, and `route()` for any.

## Usage

``` r
route(
  router,
  method,
  path,
  handler,
  layers = list(),
  cache = NULL,
  docs = TRUE,
  content_type = NULL
)

route_get(
  router,
  path,
  handler,
  layers = list(),
  cache = NULL,
  docs = TRUE,
  content_type = NULL
)

route_post(
  router,
  path,
  handler,
  layers = list(),
  docs = TRUE,
  content_type = NULL
)

route_put(
  router,
  path,
  handler,
  layers = list(),
  docs = TRUE,
  content_type = NULL
)

route_patch(
  router,
  path,
  handler,
  layers = list(),
  docs = TRUE,
  content_type = NULL
)

route_delete(
  router,
  path,
  handler,
  layers = list(),
  docs = TRUE,
  content_type = NULL
)
```

## Arguments

|  |  |
|----|----|
| `router` | A [`router()`](router.md). |
| `method` | Character vector. HTTP methods, such as `"GET"`. |
| `path` | String. A path that starts with `/`. |
| `handler` | A function, an [`event_channel()`](event_channel.md), or a fixed response. |
| `layers` | List of functions to call before `handler`. |
| `cache` | Number. Seconds to cache responses, or `NULL`. |
| `docs` | Bool. Show the route in the documentation from [`add_openapi()`](add_openapi.md)? To
describe it, write a comment above it. |
| `content_type` | String. The `Content-Type` of the values you return, unless you
return a [`response()`](response.md). |

## Value

The router, with the route added.

## Paths

Write `{name}` for one path segment and `⁠{*name}⁠` for the rest of the path,
as in `"/users/{id}"` and `"/files/{*path}"`.

A parameter is a string. To convert it, add a type:

- `{id:int}`: an integer. Use a string for an ID with leading zeros.

- `{depth:dbl}`: a number

- `{name:chr}`: a string, the same as `{name}`

If the text isn't a value of that type, the path doesn't match the route.
Clients get a 404 response for an unknown path, and a 405 for a known path with
another method. `GET` routes are also for `HEAD` requests.

## Handlers

Write a handler with any of these arguments, in any order:

- `req`, the [request](request.md), with the path parameters, the query string and the body

- `state`, the values from [`add_state()`](add_state.md)

Any other argument without a default is an error in [`serve()`](serve.md).

To read a large upload in chunks, wrap the handler in [`stream_request()`](stream_request.md).

Return text to send it as it is, a data frame or list to send JSON, and
'htmltools' tags to send HTML, as in [`as_response()`](as_response.md). Use [`response()`](response.md) to set the
status, the headers, or the format. You can also return a promise, a
[`stream_response()`](stream_response.md) or a [`stream_events()`](stream_events.md).

Any other handler is a fixed response. It is converted once and sent without R.

## Layers

Use `layers` to check requests before the handler, such as whether somebody is
signed in. They are called in order, with the same arguments.

Return `NULL` from a layer to continue. Return a [`response()`](response.md), or call
[`abort_request()`](abort_request.md), to send that and skip the rest. Any other value is an error.
You can also return a promise.

To store a value for the next layers and the handler, write
`req$user <- find_user(req)`, and end the layer with `NULL`, because the value of
an assignment in R is the assigned object.

To use a layer for every route below a line, see [`add_layer()`](add_layer.md).

## Caching

Use the `cache` argument to store a response in memory on the server. For
example, set `cache = 60` to cache the response for 60 seconds. Doorbell serves
cached responses from Rust without calling R.

Doorbell caches each path, query string, and `Accept` header separately.
Simultaneous requests for the same response only call the handler once.

Note that every client gets the same cached response. Do not use cookies in a
cached handler.

Doorbell does not cache:

- requests with an `Authorization` header

- responses that set a cookie

- responses with a `Cache-Control` of `no-store`, `no-cache`, or `private`

- responses with a `Vary` header other than `Accept`

- errors, files, and streams

## Examples

``` r
app <- router() |>
  route_get("/health", "ok") |>
  route_get("/users/{id}", \(req) list(id = req$params$id)) |>
  route_get("/search", \(req) paste("Results for", req$query$q)) |>
  route_post("/users", \(req) response(req$body, status = 201L)) |>
  route_get("/cars", \() mtcars, cache = 60) |>
  route_get("/page", \() "<h1>Hello</h1>", content_type = "text/html")
app

check_token <- function(req) {
  if (!identical(req$header("authorization"), "Bearer secret")) {
    abort_request(401L)
  }
}
router() |>
  route_get("/report", \() mtcars, layers = list(check_token))
```
