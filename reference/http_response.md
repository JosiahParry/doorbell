# Responses

`http_response()` describes a response from a route handler.
`fixed_response()` describes a response known in advance: routed to with
[`route()`](https://josiahparry.github.io/doorbell/reference/router.md),
it is served from memory by Rust and never reaches R.

## Usage

``` r
http_response(body = NULL, status = 200L, headers = list(), type = NULL)

fixed_response(body, status = 200L, type = NULL)
```

## Arguments

- body:

  A string, a raw vector, or `NULL`.

- status:

  The HTTP status code.

- headers:

  A named list of headers.

- type:

  The `Content-Type`. Defaults to `text/plain` for strings and
  `application/octet-stream` for raw vectors.
