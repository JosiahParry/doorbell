# Stream a response

Use `stream_response()` to send the body in chunks, for large exports,
newline-delimited JSON or Arrow data. `setup(stream)` is called after the status
and headers are sent.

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
| `setup`        | Function of the stream.                                 |
| `content_type` | String. The `Content-Type`, or `NULL` to choose it from 
                  the body, or from the extension of a file.               |
| `status`       | Integer. The HTTP status code.                          |
| `headers`      | Named list. Response headers.                           |

## Details

- `stream$send_chunks(next_chunk)`: call `next_chunk()` and send its value, until
  that is `NULL` or empty. Then end the response.

- `stream$send(data)`: send one chunk.

- `stream$close()`: end the response.

- `stream$on_close(callback)`: call a function after you or the client close the
  stream.

A chunk is a raw or character vector, which is sent as it is, or any other
object, which is sent as a line of JSON.

Use `send_chunks()` for files and rows. It is paused while 2 MB wait for a slow
client, so that R is free for other requests, and stopped when the client leaves.

Use `send()` if you wait for something else between chunks, such as a language
model. Write `setup` with `coro::async()` and call `await(stream$send(data))`,
which is also paused for a slow client. Return from `setup` to close the stream.
If the client leaves, `setup` is stopped, and its `on.exit()` code is run. Each
`await()` costs about 0.2 ms.

Without `await()`, all unsent data is kept in memory. In a plain function, call
`stream$close()` after the last `send()`, or the request never ends.

Streams aren't compressed or cached.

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
