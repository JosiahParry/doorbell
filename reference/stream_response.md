# Stream a response

`stream_response()` sends the status and headers, then calls `setup(stream)`
to send the body in chunks. Use it for large exports, newline-delimited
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

- `stream$send_chunks(next_chunk)` calls `next_chunk()` and sends what it
  returns, until that is `NULL` or empty. Then it ends the response.

- `stream$send(data)` sends one chunk.

- `stream$close()` ends the response.

- `stream$on_close(callback)` runs a function after you or the client
  close the stream.

A chunk is a raw or character vector, which is sent as it is, or any other
object, which is sent as a line of JSON.

Use `send_chunks()` for files and rows. If 2 MB wait for a slow client, it
pauses, and R can handle other requests. It stops when the client leaves.

Use `send()` if you wait for something else between chunks, such as a language
model. Write `setup` with `coro::async()` and call `await(stream$send(data))`,
which also pauses for a slow client. If the client leaves, `setup` stops, and
its `on.exit()` code runs. The stream closes when `setup` is done. R needs about
0.2 ms for each `await()`.

Without `await()`, `send()` returns at once, and all unsent data stays in memory.
In a plain function, call `stream$close()` after the last `send()`, or the
request never ends.

doorbell doesn't compress or cache streams.

## Value

A stream, for a [`route()`](route.md) handler to return.

## See Also

[`stream_events()`](stream_events.md) for server-sent events, [`send_stream()`](send_stream.md) for other
frameworks.

## Examples

``` r
send_rows <- function(stream) {
  row <- 0L
  stream$send_chunks(function() {
    if (row < 10000L) {
      row <<- row + 1000L
      paste0(row - 999:0, "\n")
    }
  })
}

router() |>
  route_get("/rows", \() stream_response(send_rows, "text/csv"))

# Wait a second for each result, and send it when it is ready.
send_squares <- coro::async(function(stream) {
  for (i in 1:3) {
    await(coro::async_sleep(1))
    await(stream$send(list(i = i, square = i^2)))
  }
})

router() |>
  route_get("/squares", \() {
    stream_response(send_squares, "application/x-ndjson")
  })
```
