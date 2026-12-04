# Create an HTTP/WebSocket server

Starts serving `app` in the background and returns immediately. A
drop-in replacement for
[`httpuv::startServer()`](https://rstudio.github.io/httpuv/reference/startServer.html):
`app` is a list (or environment) with any of `call`, `onHeaders`,
`onWSOpen`, `staticPaths`, and `staticPathOptions`, following the
[Rook](https://github.com/jeffreyhorner/Rook) conventions.

## Usage

``` r
startServer(host, port, app, quiet = FALSE)

startPipeServer(name, mask, app, quiet = FALSE)

startDaemonizedServer(host, port, app, quiet = FALSE)
```

## Arguments

- host:

  Address to listen on, e.g. `"127.0.0.1"` or `"0.0.0.0"`.

- port:

  Port to listen on; `0` picks a free port (see `$getPort()`).

- app:

  The application.

- quiet:

  Kept for compatibility; failures always raise an error.

- name:

  Path of the Unix domain socket, or on Windows the name of the named
  pipe, such as `"\\\\.\\pipe\\myapp"`.

- mask:

  If non-negative, the umask used while creating the socket. Ignored on
  Windows.

## Value

A
[WebServer](https://josiahparry.github.io/doorbell/reference/WebServer.md)
object.

## Details

`call(req)` returns `list(status, headers, body)` or a promise of one.
`body` can be a string, a raw vector, `NULL`, or
`list(file = path, owned = FALSE)` to stream a file (deleted afterwards
if `owned`).

Requests are processed whenever R is idle, or while
[`service()`](https://josiahparry.github.io/doorbell/reference/service.md)
runs.
