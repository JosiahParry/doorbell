# Requests

A [`route()`](https://josiahparry.github.io/doorbell/reference/route.md)
handler or layer that names a `req` argument receives the request.
doorbell reads a part of it when you ask for it.

## Details

- `req$params`: the path parameters, as a named list of strings

- `req$query`: the decoded query string, as a named list. A repeated key
  gives a longer vector.

- `req$body`: the decoded body. See below.

- `req$session`: what
  [`set_session()`](https://josiahparry.github.io/doorbell/reference/add_sessions.md)
  stored about the visitor, as a named list. It needs
  [`add_sessions()`](https://josiahparry.github.io/doorbell/reference/add_sessions.md).

- `req$method()`: the HTTP method, such as `"GET"`

- `req$path()`: the path, still percent-encoded

- `req$header(name)`: one header, or `NULL`. Case doesn't matter.

- `req$headers()`: every header, as a named character vector

- `req$cookies()`: the cookies, as a named list

- `req$query_string()`: the query string with its `?`, or `""`

- `req$body_raw()`: the body, as a raw vector

- `req$body_length()`: the size of the body in bytes

- `req$elapsed()`: seconds since the request arrived

- `req$remote_addr()`, `req$remote_port()`: the client's address

## The body

The `Content-Type` decides what `req$body` is:

- JSON: the R object from
  [`yyjsonr::read_json_raw()`](https://coolbutuseless.github.io/package/yyjsonr/reference/read_json_raw.html).
  An object is a named list, an array of numbers or strings is a vector,
  and an array of objects is a data frame. `$` fails on a vector, so
  check `is.list(req$body)` first.

- a form: a named list. A text field is a string, and a repeated field
  is a longer vector. A file is a list of `name`, `type` and `content`,
  a raw vector. A field with several files is a list of those.

- text: a string

- a type from
  [`register_content_type()`](https://josiahparry.github.io/doorbell/reference/register_content_type.md):
  what your function returns

- anything else: a raw vector

An empty body gives `NULL`. A body that doesn't match its `Content-Type`
stops the request with status 400, and so does JSON with more than 500
levels.

## Examples

``` r
router() |>
  route_get("/", \(req) paste("Hello,", req$header("user-agent"))) |>
  route_get("/users/{id}", \(req) paste("User", req$params$id)) |>
  route_get("/search", \(req) paste("Results for", req$query$q)) |>
  route_post("/sum", \(req) list(total = sum(req$body$values))) |>
  route_post("/photo", \(req) {
    photo <- req$body$photo
    paste(photo$name, "has", length(photo$content), "bytes")
  })
#> <router>
#>   GET    /
#>   GET    /users/{id}
#>   GET    /search
#>   POST   /sum
#>   POST   /photo
```
