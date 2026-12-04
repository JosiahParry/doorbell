# Serve plumber2 routes from Rust

These add routes that doorbell answers before plumber2 sees the request,
for an API running on doorbell (see
[`mask_plumber2()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)).
Everything else is handled by plumber2 exactly as before.

## Usage

``` r
api_cache(api, method, path, seconds)

api_fixed(api, method, path, response)

api_channel(api, path, channel)
```

## Arguments

- api:

  A plumber2 API.

- method:

  An HTTP method.

- path:

  The path, as written for plumber2.

- seconds:

  How long to keep a cached response.

- response:

  A
  [`fixed_response()`](https://josiahparry.github.io/doorbell/reference/http_response.md).

- channel:

  An
  [`sse_channel()`](https://josiahparry.github.io/doorbell/reference/sse_channel.md).

## Value

The API, so calls can be piped.

## Details

- `api_cache()` caches an endpoint's successful (2xx) responses to `GET`
  and `HEAD` for `seconds`, keyed by path and query string. The first
  request runs plumber2 as normal; repeats are answered from memory
  without involving R. If many requests miss at once, plumber2 runs
  once.

- `api_fixed()` answers with a
  [`fixed_response()`](https://josiahparry.github.io/doorbell/reference/http_response.md).

- `api_channel()` streams an
  [`sse_channel()`](https://josiahparry.github.io/doorbell/reference/sse_channel.md):
  clients subscribe without involving R, and `channel$publish()` reaches
  all of them.

In annotated files, `#* @cache 60` under a route caches it the same way.

Paths use plumber2's syntax (`/users/<id>`). Routes take effect when the
API starts.

## Examples

``` r
if (FALSE) { # \dontrun{
library(plumber2)
doorbell::mask_plumber2()
news <- doorbell::sse_channel()
api() |>
  api_get("/penguins", function() datasets::penguins) |>
  doorbell::api_cache("GET", "/penguins", 60) |>
  doorbell::api_fixed("GET", "/health", doorbell::fixed_response("ok")) |>
  doorbell::api_channel("/news", news) |>
  api_run(port = 8080)
} # }
```
