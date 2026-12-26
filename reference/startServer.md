# Start an 'httpuv' app

`startServer()` and `startPipeServer()` replace the 'httpuv' functions
with the same names. For a new app, use
[`router()`](https://josiahparry.github.io/doorbell/reference/router.md)
and
[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md).

## Usage

``` r
startServer(host, port, app, quiet = FALSE)

startPipeServer(name, mask, app, quiet = FALSE)

startDaemonizedServer(host, port, app, quiet = FALSE)
```

## Arguments

- host:

  String. Address to listen on, such as `"127.0.0.1"`.

- port:

  Integer. Port to listen on, or `0` for any free port.

- app:

  List or environment. The application.

- quiet:

  Not used. doorbell always reports a failure as an error.

- name:

  String. Path of the Unix domain socket, or name of the Windows named
  pipe, such as `"\\\\.\\pipe\\myapp"`.

- mask:

  Integer. The umask for creating the socket, or `NULL`. Windows ignores
  it.

## Value

A
[WebServer](https://josiahparry.github.io/doorbell/reference/Server.md)
or
[PipeServer](https://josiahparry.github.io/doorbell/reference/Server.md).

## Details

`app` is a list or environment with any of these elements:

- `call(req)` returns `list(status, headers, body)`, or a promise of
  one. `body` is a string, a raw vector, `NULL`, or `list(file = path)`.
  Add `owned = TRUE` to delete the file after sending it.

- `onHeaders(req)` sees the request before its body arrives. It returns
  `NULL` to call `call`, or a response.

- `onWSOpen(ws)` receives a
  [WebSocket](https://josiahparry.github.io/doorbell/reference/WebSocket.md).

- `staticPaths` and `staticPathOptions` (see
  [`staticPath()`](https://josiahparry.github.io/doorbell/reference/staticPath.md)).

`req` is a [Rook](https://github.com/jeffreyhorner/Rook) environment.

## See also

[`service()`](https://josiahparry.github.io/doorbell/reference/service.md),
[`stopServer()`](https://josiahparry.github.io/doorbell/reference/stopServer.md),
[`mask_httpuv()`](https://josiahparry.github.io/doorbell/reference/mask_httpuv.md)

## Examples

``` r
server <- startServer("127.0.0.1", 0, list(
  call = function(req) {
    list(status = 200L, headers = list(), body = req$PATH_INFO)
  }
))
server$getPort()
#> [1] 40915
server$stop()
```
