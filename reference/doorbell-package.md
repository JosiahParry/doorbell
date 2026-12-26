# doorbell: Fast HTTP and WebSocket Server Built in 'Rust'

Serves Hypertext Transfer Protocol (HTTP) requests and WebSocket connections from 'R'. Threads written in 'Rust' match routes, serve files, compress and cache responses, and deliver server-sent events, so 'R' runs only application code. A pipeable router builds new applications, and replacements for the functions in 'httpuv' run existing 'shiny', 'plumber2', 'fiery' and 'ambiorix' applications without changing them.

## Options

Set these before you start a server.

- `doorbell.max_body_bytes`: the largest request body or WebSocket message to
  accept, in bytes. doorbell rejects a larger body with status 413. `0` and
  the default, `Inf`, mean no limit.

- `doorbell.gzip`: compress responses? Default: `TRUE`.

- `doorbell.cache_max_bytes`: memory for each cached route, in bytes.
  Default: 64 MB.

doorbell reads these environment variables when you start the first server:

- `DOORBELL_THREADS`: how many threads serve connections. Default: one per
  core, up to 4.

- `DOORBELL_SPIN_US`: how many microseconds R polls for the next request
  before it sleeps. Use `0` for the least CPU. Default: 200.

## Author(s)

**Maintainer**: Josiah Parry <josiah@ricochet.rs> \[copyright holder\]

Authors:

- Josiah Parry <josiah@ricochet.rs> \[copyright holder\]

Other contributors:

- Posit, PBC (Tests and example site adapted from httpuv) \[copyright holder\]

## See Also

Useful links:

- <https://josiahparry.github.io/doorbell/>

- <https://github.com/JosiahParry/doorbell>

- Report bugs at <https://github.com/JosiahParry/doorbell/issues>
