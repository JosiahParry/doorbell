# Start a server

Start a server

## Usage

``` r
serve(
  router,
  host = "127.0.0.1",
  port = 8080L,
  block = !interactive(),
  open = interactive()
)
```

## Arguments

- router:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- host:

  String. Address to listen on. `"127.0.0.1"` accepts connections from
  this computer only and `"0.0.0.0"` accepts them from any.

- port:

  Integer. Port to listen on, or `0` for any free port.

- block:

  Bool. Keep serving until you interrupt R? If `FALSE`, `serve()`
  returns and the server answers requests whenever R is idle.

- open:

  Bool. Open the app in a browser?

## Value

The server, invisibly. It has these methods:

- `$url()`: the address to open

- `$getPort()`: the port

- `$isRunning()`: `TRUE` until you stop it

- `$stop()`: stop the server and close its connections

## See also

[`stopAllServers()`](https://josiahparry.github.io/doorbell/reference/stopServer.md)

## Examples

``` r
server <- router() |>
  route_get("/health", "ok") |>
  serve(port = 0, block = FALSE)
#> Serving on <http://127.0.0.1:37965>

response <- curl::curl_fetch_memory(paste0(server$url(), "/health"))
rawToChar(response$content)
#> [1] "ok"

server$stop()
```
