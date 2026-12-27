# Read a request body in chunks

With `stream_request()`, a [`route()`](route.md) handler can read a large upload in
chunks, so that the whole body is never in memory. R can send other responses
between the chunks.

## Usage

``` r
stream_request(handler)
```

## Arguments

|           |                                                              |
|-----------|--------------------------------------------------------------|
| `handler` | Function. Receives the stream, and returns the response or a 
             promise.                                                      |

## Details

The handler can use the argument `stream`, and those of any [`route()`](route.md) handler.
`stream$next_chunk()` returns a promise at once. Its value is:

- a raw vector of at most 1 MB

- `NULL` after the last chunk

If the client leaves or the server stops before the end of the body, the
promise fails, so an incomplete upload never looks complete.
It also fails after you send the response.

To wait for each chunk in a loop, write the handler with `coro::async()`, as in
the example. The value of the handler is the response.

- doorbell reads from the client only when you call `next_chunk()`. The upload
  slows down if your code is slow, so memory use stays low.

- Layers run before the body arrives, so they can reject an upload early.

- `req$body` is `NULL` in the handler and in its layers.

- The fields and files of a form are all in one body, as the browser sends it.
  To get only the file, send it as the whole body, as in
  `⁠fetch("/import", { method: "POST", body: file })⁠`.

- For a body larger than the option `doorbell.max_body_bytes`, doorbell sends a
  413 response.

- `GET` and `HEAD` routes can't use `stream_request()`.

## Value

A handler, for [`route()`](route.md) or [`route_fallback()`](route_fallback.md).

## See Also

[`stream_response()`](stream_response.md) to send a response in chunks.

## Examples

``` r
save_upload <- coro::async(function(req, stream) {
  path <- tempfile()
  file <- file(path, open = "wb")
  on.exit(close(file))
  chunk <- await(stream$next_chunk())
  while (!is.null(chunk)) {
    writeBin(chunk, file)
    chunk <- await(stream$next_chunk())
  }
  "Received"
})

router() |> route_post("/import", stream_request(save_upload))
```
