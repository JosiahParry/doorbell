# doorbell 0.0.0.9000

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
  functions behave like httpuv's. doorbell passes httpuv's test suite.
* `startPipeServer()` listens on a Unix domain socket, or a named pipe on
  Windows.
* Requests without a body run `onHeaders` and `call` in a single trip to R.
* `mask_shiny()`, `mask_plumber2()`, `mask_fiery()`, `mask_ambiorix()` and
  `mask_httpuv()` run existing apps on doorbell without changing them.
* `mask_shiny(cache_page = )` serves Shiny's rendered UI page from Rust.

## Native API

* `router()`, `route()`, `route_static()`, `route_fallback()` and `serve()`:
  routes are matched in Rust, and 404 and 405 responses never involve R.
* `fixed_response()` routes and `route(cache = )` cache hits are answered
  from memory by Rust threads. Concurrent cache misses share one call to R.

## Streaming

* `stream_response()` sends a body in chunks as R writes them (raw or text),
  for Arrow IPC record batches, newline-delimited JSON or large exports.
  `stream_upgrade()` does the same from fiery and plumber2.
* `sse()` streams events to one client; `sse_channel()` broadcasts to any
  number of clients, with subscription and delivery handled in Rust.
* plumber2 gains the `@sse` and `@cache` tags, `sse_handler()`,
  `api_cache()`, `api_fixed()` and `api_channel()`.
