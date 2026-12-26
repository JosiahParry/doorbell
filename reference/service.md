# Process requests

`service()` answers waiting requests, delivers WebSocket messages and runs
[`later::later()`](https://rdrr.io/pkg/later/man/later.html) callbacks. R does this by itself when the console is idle.
Call `service()` when R is busy running your code.

## Usage

``` r
service(timeoutMs = ifelse(interactive(), 100, 1000))

interrupt()
```

## Arguments

|  |  |
|----|----|
| `timeoutMs` | Number. Milliseconds to wait for a request. `0` or `Inf`
processes requests until you call `interrupt()`, and `NA` doesn't wait. |

## Details

`interrupt()` makes `service(0)`, [`serve()`](serve.md) or [`runServer()`](runServer.md) return.

## Value

`service()` returns `TRUE`, invisibly. `interrupt()` returns `NULL`,
invisibly.

## Examples

``` r
server <- router() |>
  route_get("/", "Hello") |>
  serve(port = 0, block = FALSE)
for (i in 1:3) {
  Sys.sleep(0.01)
  service(NA)
}
server$stop()
```
