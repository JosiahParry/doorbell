# Stream from another framework

`send_stream()` sends a stream in response to a 'fiery' or 'plumber2' request.
doorbell ignores the response that the framework sends afterward.

## Usage

``` r
send_stream(request, stream)

handle_events(handler)
```

## Arguments

|  |  |
|----|----|
| `request` | The framework's request object. |
| `stream` | A [`stream_response()`](stream_response.md) or [`stream_events()`](stream_events.md). |
| `handler` | Function. Its first argument receives the stream. |

## Details

`handle_events()` turns `⁠function(stream, ...)⁠` into a 'plumber2' handler
that streams events. The function can also have any argument of a 'plumber2'
handler. In an annotated file, the `⁠@sse⁠` tag does the same:

    #* @get /hello
    #* @sse
    function(stream) {
      stream$send("hello")
      stream$close()
    }

## Value

`send_stream()` returns `TRUE`, invisibly. `handle_events()` returns
a 'plumber2' handler.

## See Also

[`mask_plumber2()`](mask_fiery.md)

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
```
