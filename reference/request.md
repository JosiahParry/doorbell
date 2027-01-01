# Requests

Write a [`route()`](route.md) handler or layer with the argument `req` to read the request.
Each part is decoded only when you read it.

## Details

- `req$params`: the path parameters, as a named list. They are strings, unless
  the path has a type, as in `{id:int}`. See [`route()`](route.md).

- `req$query`: the decoded query string, as a named list. For a repeated key,
  the value is a longer vector.

- `req$body`: the decoded body. See below.

- `req$session`: the values from [`set_session()`](add_sessions.md), as a named list. Call
  [`add_sessions()`](add_sessions.md) first.

- `req$method()`: the HTTP method, such as `"GET"`

- `req$path()`: the path, still percent-encoded

- `req$header(name)`: one header, or `NULL`. Names aren't case-sensitive.

- `req$headers()`: every header, as a named character vector

- `req$cookies()`: the cookies, as a named list

- `req$query_string()`: the query string with its `⁠?⁠`, or `""`

- `req$body_raw()`: the body, as a raw vector

- `req$body_length()`: the size of the body in bytes

- `req$elapsed()`: seconds since the request arrived

- `req$remote_addr()`, `req$remote_port()`: the client's address

## The body

The type of `req$body` depends on the `Content-Type`:

- JSON: the R object from [`yyjsonr::read_json_raw()`](https://rdrr.io/pkg/yyjsonr/man/read_json_raw.html). An object is a named
  list, an array of numbers or strings is a vector, and an array of objects is
  a data frame. `$` fails on a vector, so check `is.list(req$body)` first.

- a form: a named list. A text field is a string, and a repeated field is a
  longer vector. A file is a list of `name`, `type` and `content`, a raw
  vector. A field with several files is a list of those.

- text: a string

- a type from [`register_content_type()`](register_content_type.md): the value of your function

- anything else: a raw vector

To read a large body in chunks instead, use [`stream_request()`](stream_request.md).

For an empty body, `req$body` is `NULL`. If you read a body that isn't valid for
its `Content-Type`, or JSON with more than 500 levels, the client gets a 400
response.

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
```
