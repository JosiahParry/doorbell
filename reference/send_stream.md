# Stream from another framework

`send_stream()` answers a 'fiery' or 'plumber2' request with a stream.
doorbell ignores the response that the framework sends afterward.

## Usage

``` r
send_stream(request, stream)

handle_events(handler)
```

## Arguments

- request:

  The framework's request object.

- stream:

  A
  [`stream_response()`](https://josiahparry.github.io/doorbell/reference/stream_response.md)
  or
  [`stream_events()`](https://josiahparry.github.io/doorbell/reference/stream_events.md).

- handler:

  Function. Its first argument receives the stream.

## Value

`send_stream()` returns `TRUE`, invisibly. `handle_events()` returns a
'plumber2' handler.

## Details

`handle_events()` turns `function(stream, ...)` into a 'plumber2'
handler that streams events. The function can also name any argument a
'plumber2' handler can. In an annotated file, the `@sse` tag does the
same:

    #* @get /hello
    #* @sse
    function(stream) {
      stream$send("hello")
      stream$close()
    }

## See also

[`mask_plumber2()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)

## Examples

``` r
library(plumber2)

api() |>
  api_get("/hello", handle_events(function(stream) {
    stream$send("hello")
    stream$close()
  })) |>
  api_get("/rows", function(request) {
    rows <- stream_response(function(stream) {
      stream$write("1\n2\n")
      stream$close()
    })
    send_stream(request, rows)
    Break
  })
#> Creating default route in request router
#> ── A plumber server ────────────────────────────────────────────────────────────
#> Serving on http://127.0.0.1:8080
#> Currently not running
```
