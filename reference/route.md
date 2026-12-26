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
  docs = NULL
)

route_get(router, path, handler, layers = list(), cache = NULL, docs = NULL)

route_post(router, path, handler, layers = list(), docs = NULL)

route_put(router, path, handler, layers = list(), docs = NULL)

route_patch(router, path, handler, layers = list(), docs = NULL)

route_delete(router, path, handler, layers = list(), docs = NULL)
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
| `docs` | [`describe_route()`](describe_route.md), or `FALSE` to leave the route out of what
[`add_openapi()`](add_openapi.md) shows. |

## Value

The router, with the route added.

## Paths

`{name}` matches one path segment and `⁠{*name}⁠` matches the rest of the path,
as in `"/users/{id}"` and `"/files/{*path}"`.
An unknown path gets a 404 response and a known path with another method
gets a 405 response. Neither calls R.
A `GET` route also answers `HEAD` requests.

## Handlers

A function handler receives the arguments it names, in any order:

- `req`, the [request](request.md), with the path parameters, the query string and the body

- `state`, the values from [`add_state()`](add_state.md)

`serve()` stops with an error if a handler needs anything else.

[`as_response()`](as_response.md) converts the return value: text stays text, a data frame or
list becomes JSON, and 'htmltools' tags become HTML.
Use [`response()`](response.md) to set the status, the headers, or the format. A handler can also return a
promise, a [`stream_response()`](stream_response.md) or a [`stream_events()`](stream_events.md).

Any other handler is a fixed response. doorbell converts it once and never
calls R for that route.

## Layers

`layers` run before the handler, in order, and can name the same arguments.
Use them for what several routes need, such as a check that somebody is
signed in.

If a layer returns `NULL`, the request continues. If it returns a
[`response()`](response.md) or calls [`abort_request()`](abort_request.md), doorbell sends that and skips the
rest. Any other value is an error. If a layer returns a promise, doorbell
waits for it.

A layer can store a value for the next layers and the handler, as in
`req$user <- find_user(req)`. In R an assignment returns its value, so end that
layer with `NULL`.

## Caching

`cache` keeps successful `GET` responses in memory for that many seconds,
one per path, query string and `Accept` header. If many clients ask at once,
R runs the handler once.

doorbell doesn't cache a response that sets a cookie, varies by any header
except `Accept`, or has a `Cache-Control` of `no-store`, `no-cache` or
`private`.
Requests with an `Authorization` header skip the cache. Don't cache a
handler that reads cookies.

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
