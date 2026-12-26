# Build a response

A handler can return a value, and doorbell converts it with [`as_response()`](as_response.md).
Use `response()` to choose the status, the headers, or the format.

## Usage

``` r
response(body = NULL, status = 200L, headers = list(), content_type = NULL)

response_file(
  path,
  status = 200L,
  headers = list(),
  content_type = NULL,
  download = NULL
)

redirect(url, status = 302L, headers = list())
```

## Arguments

|  |  |
|----|----|
| `body` | Any object, or `NULL` for no body. doorbell joins the elements of
a character vector with newlines. |
| `status` | Integer. The HTTP status code. |
| `headers` | Named list. Response headers. |
| `content_type` | String. The `Content-Type`, or `NULL` to choose it from
the body, or from the extension of a file. |
| `path` | String. The file to send. |
| `download` | String. Ask the browser to save the file under this name. |
| `url` | String. Where to send the client. |

## Details

- `response()` sends any object

- `response_file()` sends a file without reading it into R

- `redirect()` sends the client to another URL

## Value

A response, for a [`route()`](route.md) handler to return.

## The content type

Without a `content_type`, doorbell chooses it from the body: text is
`text/plain`, 'htmltools' tags are `text/html`, a raw vector is
`application/octet-stream`, and any other object is `application/json`.

With a `content_type`, doorbell writes the body in that format: JSON, HTML,
or one you added with [`register_content_type()`](register_content_type.md). It sends text and raw
vectors as they are, so you can also write the body yourself.

In JSON, a vector of length one is a single value, unless you wrap it in
[`base::I()`](https://rdrr.io/pkg/base/man/I.html). `1L` is written as `1`, and `1` as `1.0`. Row names of a data frame
aren't included.

## See Also

[`set_header()`](set_header.md), [`set_cookie()`](set_header.md), [`abort_request()`](abort_request.md)

## Examples

``` r
response("Created", status = 201L)
response(list(id = 1, tags = c("a", "b")))
response("<h1>Hello</h1>", content_type = "text/html")
redirect("/login")
```
