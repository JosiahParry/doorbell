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

`options(doorbell.max_body_bytes = 10e6)` before `serve()` refuses larger bodies with a 413.
The default has no limit.
After a form, send people to a page with `redirect("/", status = 303L)`.

## JSON

doorbell reads JSON with yyjsonr, so an array of objects is a data frame and an array of numbers is a vector.
JSON that isn't valid gets a 400 before your code sees it, when you read `req$body`.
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

`set_header()`, `set_cookie()`, `delete_cookie()`, and `set_session()` accept any value a handler can return, including a stream or a promise.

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

- The error handler can name `req`, `state`, and `error`.
  It doesn't run for `abort_request()`.
- Don't send `conditionMessage(error)` to clients. It can contain paths and SQL.
- A known path with another method gets a 405 from Rust.

## Other sites

A browser app on another site needs `allow_cors("https://example.com")` on the outer router.
Add `credentials = TRUE` only if it sends cookies.

## OpenAPI documentation

`add_openapi()` serves an OpenAPI 3.1 document at `/openapi.json` and a page at `/docs`.
It lists the routes and their path parameters by itself.
Describe the rest with examples, which also set the types:

```r
list_cars <- function(req) {
  n <- suppressWarnings(as.integer(req$query$n %||% "10"))
  if (length(n) != 1 || is.na(n)) {
    abort_request(400L, list(error = "`n` must be a number"))
  }
  head(mtcars, n)
}

app <- router() |>
  route_get(
    "/cars",
    list_cars,
    docs = describe_route(
      query = list(n = 10L),
      responses = list("200" = head(mtcars, 1))
    )
  ) |>
  route_get("/health", "ok", docs = FALSE) |>
  add_openapi("Cars")
```

- The name of the handler is the summary: `list_cars` becomes "List cars".
- `body` in `describe_route()` is an example of `req$body`.
- `docs = FALSE` leaves a route out. Use it for pages, health checks, and MCP.
- doorbell doesn't check requests against the document. Handlers still have to.
- `layers` in `add_openapi()` protects the document and the page.
  Without it, everybody can read them, even if the routes check a token.
- Other arguments become fields of the document. This one says that the routes need a bearer token:
  `add_openapi("Cars", security = list(list(key = list())), components = list(securitySchemes = list(key = list(type = "http", scheme = "bearer"))))`
- Call it once, on the outer router. It includes routes that you add later.
