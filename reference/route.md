# Add a route

`route_get()`, `route_post()`, `route_put()`, `route_patch()` and
`route_delete()` call `route()` with that method.

## Usage

``` r
route(
  router,
  method,
  path,
  handler,
  layers = list(),
  cache = NULL,
  docs = TRUE
)

route_get(router, path, handler, layers = list(), cache = NULL, docs = TRUE)

route_post(router, path, handler, layers = list(), docs = TRUE)

route_put(router, path, handler, layers = list(), docs = TRUE)

route_patch(router, path, handler, layers = list(), docs = TRUE)

route_delete(router, path, handler, layers = list(), docs = TRUE)
```

## Arguments

|  |  |
|----|----|
| `router` | A [`router()`](router.md). |
| `method` | Character vector. HTTP methods, such as `"GET"`. |
| `path` | String. A path that starts with `/`. |
| `handler` | A function, an [`event_channel()`](event_channel.md), or a fixed response. |
| `layers` | List of functions that run before `handler`. |
| `cache` | Number. Seconds to cache responses, or `NULL`. |
| `docs` | Bool. Show the route in the documentation from [`add_openapi()`](add_openapi.md)? To
describe it, write a comment above it. |

## Value

The router, with the route added.

## Paths

Write `{name}` for one path segment and `⁠{*name}⁠` for the rest of the path,
as in `"/users/{id}"` and `"/files/{*path}"`.
For an unknown path, doorbell sends a 404 response, and for a known path with
another method a 405. Neither calls R.
`GET` routes also work for `HEAD` requests.

## Handlers

Write a handler with any of these arguments, in any order:

- `req`, the [request](request.md), with the path parameters, the query string and the body

- `state`, the values from [`add_state()`](add_state.md)

`serve()` stops with an error for any other argument without a default.

To read a large upload in chunks, wrap the handler in [`stream_request()`](stream_request.md).

[`as_response()`](as_response.md) converts the return value: text is sent as it is, a data frame
or list as JSON, and 'htmltools' tags as HTML.
Use [`response()`](response.md) to set the status, the headers, or the format. A handler can also return a
promise, a [`stream_response()`](stream_response.md) or a [`stream_events()`](stream_events.md).

Any other handler is a fixed response. doorbell converts it once and never
calls R for that route.

## Layers

`layers` run before the handler, in order, with the same arguments. Use them for
a check on several routes, such as whether somebody is signed in.

Return `NULL` from a layer to continue. Return a [`response()`](response.md), or call
[`abort_request()`](abort_request.md), to send that and skip the rest. Any other value is an error.
A layer can also return a promise.

To store a value for the next layers and the handler, write
`req$user <- find_user(req)`, and end the layer with `NULL`, because an
assignment in R returns its value.

To use a layer for every route below a line, see [`add_layer()`](add_layer.md).

## Caching

Set `cache` to store successful `GET` responses in memory for that many seconds,
one per path, query string and `Accept` header. For many requests at once, R
runs the handler once.

doorbell doesn't cache a response with a cookie, a `Vary` header for anything
but `Accept`, or a `Cache-Control` of `no-store`, `no-cache` or `private`.
Requests with an `Authorization` header skip the cache. Don't cache a handler if
you read cookies in it.

## Examples

``` r
app <- router() |>
  route_get("/health", "ok") |>
  route_get("/users/{id}", \(req) list(id = req$params$id)) |>
  route_get("/search", \(req) paste("Results for", req$query$q)) |>
  route_post("/users", \(req) response(req$body, status = 201L)) |>
  route_get("/cars", \() mtcars, cache = 60)
app

check_token <- function(req) {
  if (!identical(req$header("authorization"), "Bearer secret")) {
    abort_request(401L)
  }
}
router() |>
  route_get("/report", \() mtcars, layers = list(check_token))
```
