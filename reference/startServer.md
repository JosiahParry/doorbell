# Start an 'httpuv' app

Use `startServer()` and `startPipeServer()` in place of the 'httpuv' functions
with the same names. For a new app, use [`router()`](router.md) and [`serve()`](serve.md).

## Usage

``` r
startServer(host, port, app, quiet = FALSE)

startPipeServer(name, mask, app, quiet = FALSE)

startDaemonizedServer(host, port, app, quiet = FALSE)
```

## Arguments

|         |                                                                   |
|---------|-------------------------------------------------------------------|
| `host`  | String. Address to listen on, such as `"127.0.0.1"`.              |
| `port`  | Integer. Port to listen on, or `0` for any free port.             |
| `app`   | List or environment. The application.                             |
| `quiet` | Not used. A failure is always an error.                           |
| `name`  | String. Path of the Unix domain socket, or name of the Windows    
           named pipe, such as `"\\\\.\\pipe\\myapp"`.                        |
| `mask`  | Integer. The umask for creating the socket, or `NULL`. Ignored on 
           Windows.                                                           |

## Details

`app` is a list or environment with any of these elements:

- `call(req)`: a function. Return `list(status, headers, body)`, or a promise of
  one. `body` is a string, a raw vector, `NULL`, or `list(file = path)`. Add
  `owned = TRUE` to delete the file after sending it.

- `onHeaders(req)`: a function to call before the body of the request is read.
  Return `NULL` to go on to `call`, or a response.

- `onWSOpen(ws)`: a function of a [WebSocket](WebSocket.md).

- `staticPaths` and `staticPathOptions`: see [`staticPath()`](staticPath.md).

`req` is a [Rook](https://github.com/jeffreyhorner/Rook) environment.

## Value

A [WebServer](Server.md) or [PipeServer](Server.md).

## See Also

[`service()`](service.md), [`stopServer()`](stopServer.md), [`mask_httpuv()`](mask_httpuv.md)

## Examples

``` r
server <- startServer("127.0.0.1", 0, list(
  call = function(req) {
    list(status = 200L, headers = list(), body = req$PATH_INFO)
  }
))
server$getPort()
server$stop()
```
