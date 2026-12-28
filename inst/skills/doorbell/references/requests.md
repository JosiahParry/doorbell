# Requests, responses, and errors

## Forms and files

A form field is a string, and a repeated field is a longer vector.
A file is a list of `name`, `type`, and `content`, a raw vector.

```r
upload <- function(req) {
  file <- if (is.list(req$body)) req$body$report
  if (!is.list(file)) {
    abort_request(422L, list(error = "Send a file as `report`"))
  }
  rows <- read.csv(text = rawToChar(file$content))
  list(name = file$name, rows = nrow(rows))
}

app <- router() |> route_post("/reports", upload)
```

Set `options(doorbell.max_body_bytes = 10e6)` before `serve()` to reject larger bodies with a 413.
There is no limit by default.
To read a large file in chunks, use `stream_request()`, which is in `streams.md`.
After a form, send people to a page with `redirect("/", status = 303L)`.

## JSON

doorbell reads JSON with yyjsonr, so an array of objects is a data frame and an array of numbers is a vector.
For JSON that isn't valid, doorbell sends a 400 when you read `req$body`.
The body can still be any type, so check `is.list(req$body)` before you use `$`.

`list(tags = "a")` writes `{"tags":"a"}`, and `list(tags = I("a"))` writes `{"tags":["a"]}`.
`list()` writes `[]`.

## Status, headers, and cookies

```r
create <- function(req) {
  response(req$body, status = 201L) |>
    set_header("Location", "/tasks/1") |>
    set_cookie("theme", "dark", max_age = 86400)
}

download <- function() {
  response_file("report.pdf", download = "march.pdf")
}
```

Use `set_header()`, `set_cookie()`, `delete_cookie()`, and `set_session()` on any value a handler can return, including a stream or a promise.

## Other formats

`register_content_type()` adds a reader for `req$body`, a writer for `response()`, or both:

```r
app <- router() |>
  register_content_type(
    "text/csv",
    serialize = \(x) capture.output(write.csv(x, row.names = FALSE)),
    deserialize = \(bytes) read.csv(text = rawToChar(bytes))
  ) |>
  route_get("/cars", \() response(mtcars, content_type = "text/csv")) |>
  route_post("/rows", \(req) nrow(req$body))
```

## Errors

```r
show_error <- function(req, error) {
  message(req$path(), ": ", conditionMessage(error))
  response(list(error = "Something broke"), status = 500L)
}

app <- router() |>
  route_get("/", \() stop("Out of tea")) |>
  route_fallback(\(req) response(list(error = "Not found"), status = 404L)) |>
  set_error_handler(show_error)
```

- Write the error handler with any of the arguments `req`, `state`, and `error`.
  It doesn't run for `abort_request()`.
- Don't send `conditionMessage(error)` to clients. It can contain paths and SQL.
- For a known path with another method, Rust sends a 405.

## Other sites

For a browser app on another site, use `allow_cors("https://example.com")` on the outer router.
Add `credentials = TRUE` only if it sends cookies.

## OpenAPI documentation

`add_openapi()` serves an OpenAPI 3.1 document at `/openapi.json` and a page at `/docs`.
The routes and their path parameters are in it already.
Describe the rest in a `#'` comment directly above the route.
Write the values as examples in R code, which also set the types:

```r
list_cars <- function(req) {
  n <- suppressWarnings(as.integer(req$query$n %||% "10"))
  if (length(n) != 1 || is.na(n)) {
    abort_request(400L, list(error = "`n` must be a number"))
  }
  head(mtcars, n)
}

app <- router() |>
  #' List cars
  #'
  #' @query n 10L # How many cars to return
  #' @returns head(mtcars, 1)
  route_get("/cars", list_cars) |>
  route_get("/health", "ok", docs = FALSE) |>
  add_openapi("Cars")
```

- The first paragraph is the summary. Without one, it's the name of the handler: `list_cars` is shown as "List cars".
- The tags are `@param` for the path, `@query`, `@body`, `@returns`, `@error`, `@tag`, `@deprecated`, and `@tool` for `add_mcp()`.
- `@body` is an example of `req$body`.
- `@returns` means status 200, unless you write another one: `@returns 201 example`. `@error` needs a status.
- For a content type other than JSON or plain text, write `@returns("image/png")` or `@error("text/html") 404`. The example is optional.
- doorbell reads the comments from the file, so save the app in one. In a package, write `#*` and add `KeepSource: yes` to `DESCRIPTION`.
- Use `docs = FALSE` to leave out pages and health checks.
- doorbell doesn't check requests against the document. Check them in your handlers.
- Use `layers` in `add_openapi()` to check who can read the document and the page.
  Without it, everybody can read them, even if you check a token on the routes.
- Use other arguments for other fields of the document. This is a bearer token for all routes:
  `add_openapi("Cars", security = list(list(key = list())), components = list(securitySchemes = list(key = list(type = "http", scheme = "bearer"))))`
- Call it once, on the outer router. It includes routes that you add later.
