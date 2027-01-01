# Stream from another framework

Use `send_stream()` to send a stream in response to a 'fiery' or 'plumber2'
request. The response that you return afterward is ignored.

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
| `handler` | Function. Its first argument is the stream. |

## Details

Use `handle_events()` to turn `⁠function(stream, ...)⁠` into a 'plumber2' handler
that streams events. You can also use any argument of a 'plumber2' handler in the
function. In an annotated file, use the `⁠@sse⁠` tag instead:

    #* @get /hello
    #* @sse
    function(stream) {
      stream$send("hello")
      stream$close()
    }

## Value

`TRUE`, invisibly, for `send_stream()`, and a 'plumber2' handler for
`handle_events()`.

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
      stream$send("1\n2\n")
      stream$close()
    })
    send_stream(request, rows)
    Break
  })
```
