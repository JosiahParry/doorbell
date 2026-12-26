# Stream a response

`stream_response()` sends the status and headers, then calls `setup(stream)`
to write the body in chunks. Use it for large exports, newline-delimited
JSON or Arrow data.

## Usage

``` r
stream_response(
  setup,
  content_type = "application/octet-stream",
  status = 200L,
  headers = list()
)
```

## Arguments

|                |                                                         |
|----------------|---------------------------------------------------------|
| `setup`        | Function. Receives the stream.                          |
| `content_type` | String. The `Content-Type`, or `NULL` to choose it from 
                  the body, or from the extension of a file.               |
| `status`       | Integer. The HTTP status code.                          |
| `headers`      | Named list. Response headers.                           |

## Details

- `stream$write(data)` queues a raw or character vector and returns at once.
  It returns `FALSE` after the client leaves.

- `stream$buffered()` counts the bytes the client hasn't taken yet. Wait for
  the client to catch up before you write more.

- `stream$is_open()` is `FALSE` after the client leaves or you close.

- `stream$on_close(callback)` runs a function after you or the client
  close the stream.

- `stream$close()` ends the response. Always call it, or the request never ends.

`setup` can write everything at once, or write more later from
[`later::later()`](https://rdrr.io/pkg/later/man/later.html) or a promise. If `setup` returns a promise, as a
`coro::async()` function does, the stream closes when the promise is done.

doorbell doesn't compress or cache streams.

## Value

A stream, for a [`route()`](route.md) handler to return.

## See Also

[`stream_events()`](stream_events.md) for server-sent events, [`send_stream()`](send_stream.md) for other
frameworks.

## Examples

``` r
router() |>
  route_get("/rows", \() {
    stream_response(content_type = "application/x-ndjson", function(stream) {
      for (i in 1:1000) {
        stream$write(paste0("{\"row\":", i, "}\n"))
      }
      stream$close()
    })
  })
```
