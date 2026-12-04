# Changelog

## doorbell 0.0.0.9000

First version.

### Server

- An HTTP and WebSocket server built on tokio, hyper and tower.
  Networking, parsing, compression, static files and WebSocket framing
  run on Rust threads; R runs only application code.
- Requests reach R through one channel, in batches. While serving, R
  waits on the channel directly; while the console is idle,
  [`later::later_fd()`](https://later.r-lib.org/reference/later_fd.html)
  wakes it.

### httpuv-compatible API

- [`startServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md),
  [`startPipeServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md),
  [`stopServer()`](https://josiahparry.github.io/doorbell/reference/stopServer.md),
  [`service()`](https://josiahparry.github.io/doorbell/reference/service.md),
  [`runServer()`](https://josiahparry.github.io/doorbell/reference/runServer.md),
  the `WebSocket` class, static paths and the utility functions behave
  like httpuv’s. doorbell passes httpuv’s test suite.
- [`startPipeServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md)
  listens on a Unix domain socket, or a named pipe on Windows.
- Requests without a body run `onHeaders` and `call` in a single trip to
  R.
- [`mask_shiny()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md),
  [`mask_plumber2()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md),
  [`mask_fiery()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md),
  [`mask_ambiorix()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
  and
  [`mask_httpuv()`](https://josiahparry.github.io/doorbell/reference/mask_httpuv.md)
  run existing apps on doorbell without changing them.
- `mask_shiny(cache_page = )` serves Shiny’s rendered UI page from Rust.

### Native API

- [`router()`](https://josiahparry.github.io/doorbell/reference/router.md),
  [`route()`](https://josiahparry.github.io/doorbell/reference/router.md),
  [`route_static()`](https://josiahparry.github.io/doorbell/reference/router.md),
  [`route_fallback()`](https://josiahparry.github.io/doorbell/reference/router.md)
  and
  [`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md):
  routes are matched in Rust, and 404 and 405 responses never involve R.
- [`fixed_response()`](https://josiahparry.github.io/doorbell/reference/http_response.md)
  routes and `route(cache = )` cache hits are answered from memory by
  Rust threads. Concurrent cache misses share one call to R.

### Streaming

- [`stream_response()`](https://josiahparry.github.io/doorbell/reference/stream_response.md)
  sends a body in chunks as R writes them (raw or text), for Arrow IPC
  record batches, newline-delimited JSON or large exports.
  [`stream_upgrade()`](https://josiahparry.github.io/doorbell/reference/stream_response.md)
  does the same from fiery and plumber2.
- [`sse()`](https://josiahparry.github.io/doorbell/reference/sse.md)
  streams events to one client;
  [`sse_channel()`](https://josiahparry.github.io/doorbell/reference/sse_channel.md)
  broadcasts to any number of clients, with subscription and delivery
  handled in Rust.
- plumber2 gains the `@sse` and `@cache` tags,
  [`sse_handler()`](https://josiahparry.github.io/doorbell/reference/sse_upgrade.md),
  [`api_cache()`](https://josiahparry.github.io/doorbell/reference/api_cache.md),
  [`api_fixed()`](https://josiahparry.github.io/doorbell/reference/api_cache.md)
  and
  [`api_channel()`](https://josiahparry.github.io/doorbell/reference/api_cache.md).
