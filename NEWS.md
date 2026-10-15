# httprs (development version)

First version.

## Server

* An HTTP and WebSocket server built on tokio, hyper and tower. Networking,
  parsing, compression, static files and WebSocket framing run on Rust
  threads; R runs only application code.
* Requests reach R through one channel, in batches. While serving, R waits
  on the channel directly; while the console is idle, `later::later_fd()`
  wakes it.

## httpuv-compatible API

* `startServer()`, `startPipeServer()`, `stopServer()`, `service()`,
  `runServer()`, the `WebSocket` class, static paths and the utility
  functions behave like httpuv's. httprs passes httpuv's test suite.
* Requests without a body run `onHeaders` and `call` in a single trip to R.
* `mask_shiny()`, `mask_plumber2()`, `mask_fiery()`, `mask_ambiorix()` and
  `mask_httpuv()` run existing apps on httprs without changing them.
* `mask_shiny(cache_page = )` serves Shiny's rendered UI page from Rust.

## Native API

* `router()`, `route()`, `route_static()`, `route_fallback()` and `serve()`:
  routes are matched in Rust, and 404 and 405 responses never involve R.
* `fixed_response()` routes and `route(cache = )` cache hits are answered
  from memory by Rust threads. Concurrent cache misses share one call to R.

## Server-sent events

* `sse()` streams events to one client; `sse_channel()` broadcasts to any
  number of clients, with subscription and delivery handled in Rust.
* plumber2 gains the `@sse` and `@cache` tags, `sse_handler()`,
  `api_cache()`, `api_fixed()` and `api_channel()`.
