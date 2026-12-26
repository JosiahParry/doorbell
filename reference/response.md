# Build a response

A handler can return a value, and doorbell converts it with
[`as_response()`](https://josiahparry.github.io/doorbell/reference/as_response.md).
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

- body:

  Any object, or `NULL` for no body. doorbell joins the elements of a
  character vector with newlines.

- status:

  Integer. The HTTP status code.

- headers:

  Named list. Response headers.

- content_type:

  String. The `Content-Type`, or `NULL` to choose it from the body, or
  from the extension of a file.

- path:

  String. The file to send.

- download:

  String. Ask the browser to save the file under this name.

- url:

  String. Where to send the client.

## Value

A response, for a
[`route()`](https://josiahparry.github.io/doorbell/reference/route.md)
handler to return.

## Details

- `response()` sends any object

- `response_file()` sends a file without reading it into R

- `redirect()` sends the client to another URL

## The content type

Without a `content_type`, the body decides it: text is `text/plain`,
'htmltools' tags are `text/html`, a raw vector is
`application/octet-stream`, and any other object is `application/json`.

With one, doorbell writes the body in that format. It can write JSON and
HTML, and what you add with
[`register_content_type()`](https://josiahparry.github.io/doorbell/reference/register_content_type.md).
It sends text and raw vectors as they are, so you can also write the
body yourself. In JSON, a vector of length one is a single value. Use
[`base::I()`](https://rdrr.io/r/base/AsIs.html) to make it an array.
`1L` becomes `1`, and `1` becomes `1.0`. A data frame loses its row
names.

## See also

[`set_header()`](https://josiahparry.github.io/doorbell/reference/set_header.md),
[`set_cookie()`](https://josiahparry.github.io/doorbell/reference/set_header.md),
[`abort_request()`](https://josiahparry.github.io/doorbell/reference/abort_request.md)

## Examples

``` r
response("Created", status = 201L)
#> <response 201>
#>   Content-Type: text/plain; charset=UTF-8
#> 
#> Created
response(list(id = 1, tags = c("a", "b")))
#> <response 200>
#>   Content-Type: application/json
#> 
#> {"id":1.0,"tags":["a","b"]}
response("<h1>Hello</h1>", content_type = "text/html")
#> <response 200>
#>   Content-Type: text/html; charset=UTF-8
#> 
#> <h1>Hello</h1>
redirect("/login")
#> <response 302>
#>   Location: /login
```
