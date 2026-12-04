# How doorbell works

R runs one thing at a time. A web server for R is fast to the extent
that it keeps work off R’s thread, and costs little whenever R has to be
involved. This article explains how doorbell does both, and how we
measured it.

![How a request moves through doorbell: Rust threads handle connections,
parsing, static files, routing and caching; only requests that need R
cross the event channel to R’s main
thread.](../reference/figures/architecture.svg)

How a request moves through doorbell: Rust threads handle connections,
parsing, static files, routing and caching; only requests that need R
cross the event channel to R’s main thread.

## Two kinds of threads

**Rust threads** do everything that doesn’t need R. A
[tokio](https://tokio.rs) runtime accepts connections;
[hyper](https://hyper.rs) parses HTTP/1.1, handles keep-alive and
pipelining, and upgrades WebSockets;
[tower-http](https://github.com/tower-rs/tower-http) compresses
responses and serves files. doorbell adds the router, the response
cache, the static file cache, and server-sent event streams. All of it
runs in parallel on a small pool of threads (`DOORBELL_THREADS`, by
default the number of cores up to four).

**R’s main thread** runs your handlers, and nothing else.

## Handing requests to R

When a request needs R, a Rust thread puts it on a channel and waits for
a reply. R takes requests off the channel in batches, runs the handlers,
and calls `respond()`, which sends the response back on a one-shot
channel to the waiting Rust thread. Rust writes it to the client while R
moves on.

R gets requests in one of two ways:

- **While serving**
  ([`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md),
  [`runServer()`](https://josiahparry.github.io/doorbell/reference/runServer.md),
  [`service()`](https://josiahparry.github.io/doorbell/reference/service.md)),
  R blocks waiting on the channel itself. A request wakes it directly,
  and when traffic is heavy it spins briefly before sleeping so the next
  request doesn’t pay for a wake-up.
- **While the console is idle**, a background server still works. When
  requests arrive, a Rust task writes a byte to a socket that
  [`later::later_fd()`](https://later.r-lib.org/reference/later_fd.html)
  watches, and later runs a callback that drains the channel. Bursts of
  requests ring the bell once.

httpuv takes a different approach: every request travels through later
several times (setting up the request environment, `onHeaders`, each
chunk of the body, and the call itself). doorbell makes one trip per
request, and only that trip runs R code.

## Requests stay in Rust

The request object R receives is a handle to Rust data, built with
[extendr](https://extendr.github.io). `req$header("x")` or `req$body()`
reads from Rust when called; nothing is copied into R until a handler
asks for it. A request body stays in Rust until `req$body()` is called,
which is why uploads are several times faster than with httpuv.

For httpuv-style apps, doorbell still builds the full Rook environment
they expect, but in a single pass: all the variables come back from Rust
as one character vector and one call to
[`list2env()`](https://rdrr.io/r/base/list2env.html).

## What never touches R

Each of these is answered on a Rust thread, at the same speed whether R
is idle or busy running a long computation:

- static files (small files from a memory cache, checked for changes
  once a second; large files and range requests streamed from disk);
- unmatched routes (404) and unsupported methods (405);
- [`fixed_response()`](https://josiahparry.github.io/doorbell/reference/http_response.md)
  routes;
- cache hits on routes with `cache =`;
- subscriptions to an
  [`sse_channel()`](https://josiahparry.github.io/doorbell/reference/sse_channel.md),
  and delivery of each published event;
- WebSocket framing and keep-alive comments on event streams.
- gzip for responses served from memory: each stored response is
  compressed once, the first time a client asks, and reused after that.

## Benchmarks

See
[Benchmarks](https://josiahparry.github.io/doorbell/articles/benchmarks.md)
for measurements against httpuv and how to reproduce them.

## Limitations

- Windows, including named-pipe servers, has not been tested yet beyond
  compiling the Rust code for it.
- HTTP/2 is not enabled yet.
- When the console is idle, waking R goes through later, which adds tens
  of microseconds per burst of requests compared with
  [`service()`](https://josiahparry.github.io/doorbell/reference/service.md).
