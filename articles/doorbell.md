# Get started

doorbell serves HTTP from Rust threads and hands R only the requests
your code needs to see. This article covers the native API: a router of
routes, served with
[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md).
If you have an existing Shiny, plumber2, fiery or ambiorix app, see
[`vignette("frameworks")`](https://josiahparry.github.io/doorbell/articles/frameworks.md)
instead.

## Routes

A router is a list of routes. Each route is an HTTP method, a path and a
handler:

``` r

library(doorbell)

app <- router() |>
  route("GET", "/", function(req) "Hello from R") |>
  route("POST", "/echo", function(req) req$body())

serve(app, port = 8080)
```

[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md)
blocks and keeps serving until you interrupt it. With `block = FALSE` it
returns a server object instead, and requests are served whenever R is
idle; call `$stop()` on it when you’re done.

``` r

server <- serve(app, port = 8080, block = FALSE)
server$getPort()
server$stop()
```

## Paths and parameters

[name](https://github.com/christopherkenny/name) matches one path
segment, and `{*name}` matches the rest of the path. A handler that
takes a second argument receives the matched values as a named list,
already percent-decoded:

``` r

app <- router() |>
  route("GET", "/users/{id}", function(req, params) {
    paste("user", params$id)
  }) |>
  route("GET", "/files/{*path}", function(req, params) {
    paste("file", params$path)
  })
```

Matching happens in Rust. A request for a path no route matches gets a
404, and a request with a method the path doesn’t support gets a 405
listing the allowed methods, without involving R. A `GET` route also
answers `HEAD`.

To handle unmatched requests in R, add a fallback:

``` r

app <- app |>
  route_fallback(function(req) http_response("Nothing here", status = 404L))
```

## Requests

The request object reads from Rust on demand: nothing is copied into R
until you ask for it.

| Method              | Returns                                        |
|:--------------------|:-----------------------------------------------|
| `req$method()`      | The method, e.g. `"GET"`                       |
| `req$path()`        | The path, without the query string             |
| `req$query()`       | The query string with its leading `?`, or `""` |
| `req$header(name)`  | One header, case-insensitive, or `NULL`        |
| `req$headers()`     | All headers, as a named character vector       |
| `req$body()`        | The body as a raw vector                       |
| `req$body_length()` | The body’s size in bytes                       |
| `req$remote_addr()` | The client’s address                           |

## Responses

A handler returns one of:

- a string, sent as `200` with `text/plain`;
- a raw vector, sent as `200` with `application/octet-stream`;
- an
  [`http_response()`](https://josiahparry.github.io/doorbell/reference/http_response.md),
  for any status, type or headers;
- a promise of any of these, for asynchronous work;
- [`sse()`](https://josiahparry.github.io/doorbell/reference/sse.md),
  for an event stream (see
  [`vignette("sse")`](https://josiahparry.github.io/doorbell/articles/sse.md)).

``` r

app <- router() |>
  route("GET", "/penguins", function(req) {
    http_response(
      yyjsonr::write_json_raw(datasets::penguins),
      type = "application/json"
    )
  }) |>
  route("GET", "/teapot", function(req) {
    http_response("I'm a teapot", status = 418L)
  })
```

An error in a handler becomes a `500` response with the error message.

## Responses that skip R

Some responses don’t need R at all.

**Fixed responses** are known when you define the route. Rust serves
them from memory:

``` r

app <- router() |>
  route("GET", "/health", fixed_response("ok")) |>
  route("GET", "/robots.txt", fixed_response("User-agent: *\nDisallow:"))
```

**Cached routes** run R once per URL and keep the response in Rust for
the given number of seconds. Repeat requests are answered without R. If
many requests for the same URL arrive at once, R runs the handler once
and they all receive its response:

``` r

app <- router() |>
  route("GET", "/report/{id}", function(req, params) {
    build_report(params$id)
  }, cache = 300)
```

Only successful (`2xx`) responses to `GET` and `HEAD` are cached, keyed
by path and query string. Responses carry an `x-doorbell-cache` header
saying `HIT` or `MISS`.

**Static files** are served from a directory:

``` r

app <- router() |>
  route_static("/assets", "www")
```

Small files are kept in memory and checked for changes once a second.
Larger files, and range requests, are streamed from disk.

## Asynchronous handlers

A handler can return a promise. doorbell sends the response when it
resolves and keeps serving other requests in the meantime:

``` r

app <- router() |>
  route("GET", "/slow", function(req) {
    promises::promise(function(resolve, reject) {
      later::later(function() resolve("done"), 2)
    })
  })
```

Anything that produces promises works: `promises`, `mirai`, `future`, or
[`coro::async()`](https://coro.r-lib.org/reference/async.html)
functions.

## Where requests run

R is single threaded, so handlers run one at a time on R’s main thread.
Everything else (accepting connections, parsing, routing, static files,
cache hits, compression) runs on a pool of Rust threads. Set
`DOORBELL_THREADS` before the first server starts to change its size;
the default is the number of cores, up to four.

While
[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md)
or
[`service()`](https://josiahparry.github.io/doorbell/reference/service.md)
runs, R waits for requests directly. When the R console is idle,
requests reach R through the later event loop, so a background server
keeps working while you use the console.
