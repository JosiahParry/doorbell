# Process requests

Call `service()` in long-running code to process waiting requests, WebSocket
messages, and [`later::later()`](https://rdrr.io/pkg/later/man/later.html) callbacks. You don't need it while the console is
idle.

## Usage

``` r
service(timeoutMs = ifelse(interactive(), 100, 1000))

interrupt()
```

## Arguments

|  |  |
|----|----|
| `timeoutMs` | Number. Milliseconds to wait for a request. Use `0` or `Inf`
to process requests until you call `interrupt()`, and `NA` not to wait. |

## Details

Call `interrupt()` to return from `service(0)`, [`serve()`](serve.md) or [`runServer()`](runServer.md).

## Value

`TRUE` for `service()`, and `NULL` for `interrupt()`, both invisibly.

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
