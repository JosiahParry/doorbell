# Streamed responses

Return `stream_response(setup)` from a handler to send the body in
chunks as R produces them, for example Arrow IPC record batches,
newline-delimited JSON, or a large export. The status and headers go out
at once; then `setup(stream)` runs and writes chunks with
`stream$write(data)`, where `data` is a raw vector, or a character
vector sent as UTF-8 text.

## Usage

``` r
stream_response(
  setup,
  type = "application/octet-stream",
  status = 200L,
  headers = list()
)

stream_upgrade(
  request,
  setup,
  type = "application/octet-stream",
  status = 200L,
  headers = list()
)
```

## Arguments

- setup:

  A function of one argument, the stream.

- type:

  The `Content-Type` of the response.

- status:

  The HTTP status code.

- headers:

  A named list or character vector of extra response headers.

- request:

  The framework's request object.

## Value

`stream_response()` returns an object to return from a handler.
`stream_upgrade()` returns `TRUE`, invisibly.

## Details

Writing never blocks: each chunk is handed to Rust and sent as soon as
the client can take it. Write everything in `setup`, or schedule more
writes with
[`later::later()`](https://later.r-lib.org/reference/later.html),
promises or
[`coro::async()`](https://coro.r-lib.org/reference/async.html)
functions. `stream$buffered()` reports bytes written but not yet sent,
so a producer can wait for a slow client before writing more.

The response ends when `stream$close()` is called, the client
disconnects, or, if `setup` returns a promise, that promise settles.
Remember to close the stream: until then the client keeps waiting for
more. `stream$is_open()` is `FALSE` once the client has gone, and
functions registered with `stream$on_close()` run in every case.

Streamed responses are never compressed or cached, and are sent with
chunked transfer encoding.

`stream_upgrade()` does the same from inside a framework running on
doorbell, like
[`sse_upgrade()`](https://josiahparry.github.io/doorbell/reference/sse_upgrade.md).

## See also

[`sse()`](https://josiahparry.github.io/doorbell/reference/sse.md) for
server-sent events.

## Examples

``` r
app <- router() |>
  route("GET", "/numbers", function(req) {
    stream_response(function(stream) {
      for (i in 1:10) stream$write(paste0(i, "\n"))
      stream$close()
    }, type = "text/plain")
  })

# An Arrow IPC stream, sent 64 KB at a time.
if (requireNamespace("nanoarrow", quietly = TRUE)) {
  app <- router() |>
    route("GET", "/cars", function(req) {
      con <- rawConnection(raw(), "wb")
      nanoarrow::write_nanoarrow(datasets::mtcars, con)
      ipc <- rawConnectionValue(con)
      close(con)
      stream_response(function(stream) {
        for (i in seq(1, length(ipc), by = 65536)) {
          stream$write(ipc[i:min(i + 65535, length(ipc))])
        }
        stream$close()
      }, type = "application/vnd.apache.arrow.stream")
    })
}
```
