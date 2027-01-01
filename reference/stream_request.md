# Read a request body in chunks

Use `stream_request()` in a [`route()`](route.md) to read a large upload in chunks, without
having all of it in memory. R can send other responses between the chunks.

## Usage

``` r
stream_request(handler)
```

## Arguments

|           |                                                               |
|-----------|---------------------------------------------------------------|
| `handler` | Function with the argument `stream`. Return the response or a 
             promise.                                                       |

## Details

Write the handler with the argument `stream`, and those of any [`route()`](route.md) handler.
Call `stream$next_chunk()` to get a promise of:

- a raw vector of at most 1 MB

- `NULL` after the last chunk

The promise fails if the client leaves or you stop the server before the end of
the body, and after you send the response.

To wait for each chunk in a loop, write the handler with `coro::async()`, as in
the example. Return the response from it.

- The next part of the upload is read only when you call `next_chunk()`, so memory
  use stays low in slow code.

- Use layers to reject an upload before the body is read.

- `req$body` is `NULL` in the handler and in its layers.

- The fields and files of a form are all in one body. To get only the file, send it
  as the whole body, as in `⁠fetch("/import", { method: "POST", body: file })⁠`.

- For a body larger than the option `doorbell.max_body_bytes`, the client gets a
  413 response.

- You can't use `stream_request()` for `GET` and `HEAD` routes.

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
