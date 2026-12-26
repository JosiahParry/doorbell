# Process requests

`service()` answers waiting requests, delivers WebSocket messages and
runs [`later::later()`](https://later.r-lib.org/reference/later.html)
callbacks. R does this by itself when the console is idle. Call
`service()` when R is busy running your code.

## Usage

``` r
service(timeoutMs = ifelse(interactive(), 100, 1000))

interrupt()
```

## Arguments

- timeoutMs:

  Number. Milliseconds to wait for a request. `0` or `Inf` processes
  requests until you call `interrupt()`, and `NA` doesn't wait.

## Value

`service()` returns `TRUE`, invisibly. `interrupt()` returns `NULL`,
invisibly.

## Details

`interrupt()` makes `service(0)`,
[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md)
or
[`runServer()`](https://josiahparry.github.io/doorbell/reference/runServer.md)
return.

## Examples

``` r
server <- router() |>
  route_get("/", "Hello") |>
  serve(port = 0, block = FALSE)
#> Serving on <http://127.0.0.1:44903>
for (i in 1:3) {
  Sys.sleep(0.01)
  service(NA)
}
server$stop()
```
