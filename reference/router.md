# Route requests to R functions

Build an app as a set of routes, then
[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md)
it. Routes are matched in Rust before R sees the request: unmatched
paths get 404, wrong methods get 405 with an `Allow` header, and
[`fixed_response()`](https://josiahparry.github.io/doorbell/reference/http_response.md)
routes are answered without R at all.

## Usage

``` r
router()

route(router, method, path, handler, cache = NULL)

route_static(router, path, dir, ...)

route_fallback(router, handler)
```

## Arguments

- router:

  A router.

- method:

  An HTTP method, e.g. `"GET"`.

- path:

  The path pattern.

- handler:

  A function, a
  [`fixed_response()`](https://josiahparry.github.io/doorbell/reference/http_response.md),
  or an
  [`sse_channel()`](https://josiahparry.github.io/doorbell/reference/sse_channel.md).

- cache:

  Seconds to cache a function handler's responses, or `NULL` for no
  caching. Successful (2xx) responses to `GET` and `HEAD` are kept in
  Rust, keyed by path and query string, and served without calling R
  until they expire. If many requests miss at once, R runs the handler
  once and they all get its response. Each route holds at most
  `getOption("doorbell.cache_max_bytes")` (64 MB by default). Responses
  carry an `x-doorbell-cache: HIT` or `MISS` header.

- dir:

  A directory to serve under `path`; see
  [`staticPath()`](https://josiahparry.github.io/doorbell/reference/staticPath.md).

- ...:

  Passed to
  [`staticPath()`](https://josiahparry.github.io/doorbell/reference/staticPath.md).

## Value

The router, so calls can be piped.

## Details

Paths use `{name}` for a parameter and `{*name}` for the rest of the
path, e.g. `"/users/{id}"` or `"/files/{*path}"`. A route matches `HEAD`
requests too if it matches `GET`.

A handler is `function(req)` or `function(req, params)`, where `params`
is a named list of the path parameters. It returns one of:

- a string: `200` with `text/plain`;

- a raw vector: `200` with `application/octet-stream`;

- an
  [`http_response()`](https://josiahparry.github.io/doorbell/reference/http_response.md);

- a promise of any of these.

## Examples

``` r
app <- router() |>
  route("GET", "/", function(req) "Hello") |>
  route("GET", "/users/{id}", function(req, params) {
    paste("user", params$id)
  }) |>
  route("GET", "/health", fixed_response("ok"))
```
