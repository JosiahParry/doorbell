# doorbell: Fast HTTP and WebSocket Server Built in 'Rust'

Serve Hypertext Transfer Protocol (HTTP) requests and WebSocket connections from 'R'. Build an application with a pipeable router, or run an existing 'shiny', 'plumber2', 'fiery' or 'ambiorix' application without changing it. Routes, files, compression, caching, and server-sent events are handled in 'Rust' threads, so that 'R' is used only for application code.

## Options

Set these before you start a server.

- `doorbell.max_body_bytes`: the largest request body or WebSocket message to
  accept, in bytes. A larger body is rejected with status 413. `0` and the
  default, `Inf`, mean no limit.

- `doorbell.gzip`: compress responses? Default: `TRUE`.

- `doorbell.cache_max_bytes`: memory for each cached route, in bytes.
  Default: 64 MB.

Set these environment variables before you start the first server:

- `DOORBELL_THREADS`: the number of threads for connections. Default: one per
  core, up to 4.

- `DOORBELL_SPIN_US`: how many microseconds to poll for the next request before
  R sleeps. Use `0` for the least CPU. Default: 200.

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
