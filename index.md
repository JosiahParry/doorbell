# doorbell

doorbell is an HTTP and WebSocket server for R written in Rust.
Networking, request parsing, routing, static files, caching, compression
and WebSocket framing all run on [tokio](https://tokio.rs) threads,
built on [hyper](https://hyper.rs) and
[tower](https://github.com/tower-rs/tower). R only runs your handlers.

It does three things:

- **A drop in replacement for httpuv** doorbell implements httpuv’s API.
  Shiny, plumber2, fiery and ambiorix run on it with one call such as
  [`mask_shiny()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md).
- **Adds what httpuv can’t do.** Routing in Rust, responses cached in
  Rust, server-sent events and broadcast channels.
- **Gives new apps a fast native API.**
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md),
  [`route()`](https://josiahparry.github.io/doorbell/reference/router.md)
  and
  [`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md).

## Installation

doorbell needs a Rust toolchain ([rustup.rs](https://rustup.rs)).

``` r

# install.packages("pak")
pak::pak("JosiahParry/doorbell")
```

## A native app

``` r

library(doorbell)

app <- router() |>
  route("GET", "/", function(req) "Hello from R") |>
  route("GET", "/users/{id}", function(req, params) paste("user", params$id)) |>
  route("GET", "/penguins", function(req) {
    http_response(yyjsonr::write_json_raw(datasets::penguins), type = "application/json")
  }, cache = 60) |>
  route("GET", "/health", fixed_response("ok")) |>
  route_static("/assets", "www")

serve(app, port = 8080)
```

Routes are matched in Rust before R sees the request. Unknown paths get
a 404 and wrong methods a 405 without R.
[`fixed_response()`](https://josiahparry.github.io/doorbell/reference/http_response.md)
routes and cache hits are answered from memory by the server threads.

## Existing apps

``` r

doorbell::mask_shiny(cache_page = 60)   # cache the rendered UI page in Rust
shiny::runApp("my-app")
```

``` r

library(plumber2)
doorbell::mask_plumber2()

api("api.R") |>
  doorbell::api_cache("GET", "/report/<id>", seconds = 300) |>
  api_run(port = 8080)
```

In plumber2 annotation files, `#* @cache 60` caches a route and
`#* @sse` turns it into an event stream.

## Server-sent events

``` r

news <- sse_channel()

app <- router() |>
  route("GET", "/news", news) |>                  # subscribing never touches R
  route("GET", "/ticks", function(req) {
    sse(function(stream) {
      tick <- function() {
        if (!stream$is_open()) return()
        stream$send(format(Sys.time()), event = "tick")
        later::later(tick, 1)
      }
      tick()
    })
  })

serve(app, port = 8080, block = FALSE)
news$publish("{\"headline\": \"hello\"}", event = "news")  # one call, every subscriber
```

## Streamed responses

[`stream_response()`](https://josiahparry.github.io/doorbell/reference/stream_response.md)
sends a body in chunks as R produces it, such as newline-delimited JSON
or an Arrow IPC stream:

``` r

app <- router() |>
  route("GET", "/rows", function(req) {
    stream_response(function(stream) {
      for (i in 1:1000) stream$write(paste0("{\"row\": ", i, "}\n"))
      stream$close()
    }, type = "application/x-ndjson")
  })
```

WebSockets take binary messages too: `ws$send(raw_vector)`.

## Performance

Measured on an Apple Silicon laptop with one R process, 32 keep-alive
connections, against httpuv in its fastest mode. Requests per second.

| Workload              | httpuv | doorbell (drop-in) | doorbell (router) |
|:----------------------|-------:|-------------------:|------------------:|
| Text response from R  | 35,700 |             57,000 |            82,900 |
| 10 KB upload          |  5,600 |             24,300 |            67,400 |
| Static file           | 31,100 |            182,400 |           182,800 |
| Cached or fixed route |        |                    |           183,800 |

Existing frameworks, unchanged code:

| Framework                      | httpuv | doorbell | With Rust caching |
|:-------------------------------|-------:|---------:|------------------:|
| Shiny UI page                  |    208 |      271 |            41,700 |
| plumber2 JSON endpoint (45 KB) |    833 |      870 |            37,700 |
| fiery                          |  4,160 |    5,650 |                   |
| ambiorix                       |  6,020 |    7,050 |                   |

Under 1,000 concurrent connections every request succeeds, and a
broadcast channel delivered 100,000 events to 500 subscribers without a
loss. See the [benchmarks
article](https://josiahparry.github.io/doorbell/articles/benchmarks.html)
for methods and caveats.

## Status

doorbell is experimental. It passes httpuv’s own test suite, and Shiny,
plumber2, fiery and ambiorix apps run on it, but the API may change.
