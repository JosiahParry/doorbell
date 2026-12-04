# doorbell: Fast HTTP and WebSocket Server Built in Rust

An HTTP and WebSocket server for R built on 'tokio', 'hyper' and
'tower'. Networking, routing, static files, response caching,
compression and WebSocket framing run on Rust threads, so R only runs
application code. Implements the 'httpuv' API, so existing 'shiny',
'plumber2', 'fiery' and 'ambiorix' apps run on it unchanged, and adds a
native router, cached and fixed routes, and server-sent events.

## Options

Set these before starting a server.

- `doorbell.max_body_bytes`: the largest request body accepted, in
  bytes. Larger requests get a 413 response, before the body is read
  when the client declares its size. Default: no limit.

- `doorbell.gzip`: compress responses for clients that accept gzip.
  Default: `TRUE`.

- `doorbell.cache_max_bytes`: memory each cached route may use for
  responses. Default: 64 MB.

Environment variables, read when the first server starts:

- `DOORBELL_THREADS`: Rust worker threads. Default: the number of cores,
  up to 4.

- `DOORBELL_SPIN_US`: how long R spins waiting for the next request
  before sleeping, in microseconds, while serving. Spinning saves the
  cost of waking R (about 12 microseconds) when requests or messages
  arrive in quick succession; set 0 to use the least CPU. Default: 200.

## See also

Useful links:

- <https://josiahparry.github.io/doorbell/>

- <https://github.com/JosiahParry/doorbell>

- Report bugs at <https://github.com/JosiahParry/doorbell/issues>

## Author

**Maintainer**: Josiah Parry <josiah@ricochet.rs>

Authors:

- Josiah Parry <josiah@ricochet.rs>

Other contributors:

- Posit, PBC (tests and example site adapted from httpuv) \[copyright
  holder\]
