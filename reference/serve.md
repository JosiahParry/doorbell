# Start a server

Call `serve()` to print the routes and the address, and serve the app until you
press Ctrl-C.

## Usage

``` r
serve(
  router,
  host = "127.0.0.1",
  port = 8080L,
  block = TRUE,
  open = interactive()
)
```

## Arguments

|  |  |
|----|----|
| `router` | A [`router()`](router.md). |
| `host` | String. Address to listen on. Use `"127.0.0.1"` for connections from
this computer only, and `"0.0.0.0"` for connections from any. |
| `port` | Integer. Port to listen on, or `0` for any free port. |
| `block` | Bool. Keep serving until you interrupt R? If `FALSE`, you can use the
console, and requests are handled whenever R is idle. |
| `open` | Bool. Open the app in a browser? |

## Value

The server, invisibly. It has these methods:

- `⁠$url()⁠`: the address to open

- `⁠$getPort()⁠`: the port

- `⁠$isRunning()⁠`: `TRUE` until you stop it

- `⁠$stop()⁠`: stop the server and close its connections.

## See Also

[`stopAllServers()`](stopServer.md)

## Examples

``` r
server <- router() |>
  route_get("/health", "ok") |>
  serve(port = 0, block = FALSE)

response <- curl::curl_fetch_memory(paste0(server$url(), "/health"))
rawToChar(response$content)

server$stop()
```
