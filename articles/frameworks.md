# Existing frameworks

doorbell implements the httpuv API:
[`startServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md),
[`service()`](https://josiahparry.github.io/doorbell/reference/service.md),
the `WebSocket` class, static paths and the rest. Frameworks built on
httpuv can run on doorbell without changing their code.

## Switching a framework to doorbell

Call the framework’s `mask_*()` function before starting the app:

``` r

doorbell::mask_shiny()
shiny::runApp("my-app")
```

| Framework | Call |
|:---|:---|
| Shiny | [`mask_shiny()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md) |
| plumber2 | [`mask_plumber2()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md) |
| fiery | [`mask_fiery()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md) |
| ambiorix | [`mask_ambiorix()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md) |
| Anything importing httpuv | `mask_httpuv("pkg")` |

A mask rebinds the httpuv functions the framework uses to their doorbell
versions for the rest of the session;
[`unmask_httpuv()`](https://josiahparry.github.io/doorbell/reference/mask_httpuv.md)
puts them back. It changes another package’s namespace at runtime, so
treat it as a way to try doorbell, not something to ship inside a
package.

ambiorix calls httpuv as
[`httpuv::startServer()`](https://rstudio.github.io/httpuv/reference/startServer.html),
so
[`mask_ambiorix()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
masks httpuv itself, which redirects those calls for every package in
the session.

## What changes, and what doesn’t

The framework still handles every request in R exactly as before, so how
much faster it gets depends on how much of each request was the server’s
work. In our benchmarks:

| Framework     |      httpuv |    doorbell |
|:--------------|------------:|------------:|
| fiery         | 4,160 req/s | 5,650 req/s |
| ambiorix      | 6,020 req/s | 7,050 req/s |
| plumber2      | 1,700 req/s | 1,890 req/s |
| Shiny UI page |   208 req/s |   271 req/s |

Some work moves off R’s thread regardless of the framework:

- Static files registered as static paths are served by Rust threads,
  and keep loading while R is busy. A Shiny app running a long
  computation still serves its JavaScript and CSS.
- Request bodies are read in Rust and handed to R in one piece, instead
  of chunk by chunk.
- Compression and WebSocket framing happen on Rust threads.

The large speedups come from answering requests in Rust instead of R,
which needs a little help from you.

## plumber2: serving routes from Rust

For an API on doorbell,
[`api_cache()`](https://josiahparry.github.io/doorbell/reference/api_cache.md)
caches an endpoint’s responses in Rust. The first request for a URL runs
plumber2 as usual; repeats are answered from memory:

``` r

library(plumber2)
doorbell::mask_plumber2()

api("api.R") |>
  doorbell::api_cache("GET", "/penguins", seconds = 60) |>
  doorbell::api_fixed("GET", "/health", doorbell::fixed_response("ok")) |>
  api_run(port = 8080)
```

A cached plumber2 endpoint returning 45 KB of JSON went from about 870
to about 37,700 requests per second.

In annotation files, use the `@cache` tag:

``` r

#* @get /penguins
#* @cache 60
function() {
  datasets::penguins
}
```

Paths use plumber2’s syntax (`/users/<id>`). Everything not routed this
way is handled by plumber2 exactly as before, including its parsers,
serializers, authentication and hooks.

plumber2 can also stream server-sent events, with the `@sse` tag or
[`sse_handler()`](https://josiahparry.github.io/doorbell/reference/sse_upgrade.md);
see
[`vignette("sse")`](https://josiahparry.github.io/doorbell/articles/sse.md).

## Shiny: caching the UI page

Shiny renders its UI page in R on every visit. If your `ui` doesn’t
depend on the request, doorbell can cache the rendered page:

``` r

doorbell::mask_shiny(cache_page = 60)
shiny::runApp("my-app")
```

The page went from about 270 to about 41,700 requests per second, and
sessions work exactly as before: everything after the page load happens
over the WebSocket. Don’t use `cache_page` when `ui` is a function of
the request, for example to show different content to different users.

## Compatibility notes

doorbell passes httpuv’s own test suite, with two deliberate
differences:

- hyper rejects malformed requests that httpuv’s parser accepted, such
  as HTTP/0.9 request lines and raw backslashes in the path.
- Static file responses support range requests and conditional requests
  through tower-http. An `If-Modified-Since` date with the wrong weekday
  is ignored, as RFC 9110 requires.

doorbell adds a `doorbell.request` field to the Rook environment it
passes to apps, which is how
[`sse_upgrade()`](https://josiahparry.github.io/doorbell/reference/sse_upgrade.md)
reaches the underlying request.
