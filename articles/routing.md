# Routing and requests

Match paths and read what the client sent.

```r
library(doorbell)

show_book <- function(req) {
  list(shelf = req$params$shelf, book = as.integer(req$params$book))
}

search_books <- function(req) {
  limit <- as.integer(req$query$limit %||% "10")
  list(text = req$query$q, limit = limit)
}

add_book <- function(req) {
  response(list(title = req$body$title), status = 201L)
}

app <- router() |>
  route_get("/shelves/{shelf}/books/{book}", show_book) |>
  route_get("/search", search_books) |>
  route_post("/books", add_book) |>
  route_get("/files/{*path}", \(req) req$params$path)

serve(app, port = 8080)
```

```sh
curl localhost:8080/shelves/poetry/books/12
#> {"shelf":"poetry","book":12}
curl 'localhost:8080/search?q=tea&limit=5'
#> {"text":"tea","limit":5}
curl localhost:8080/files/2026/notes.txt
#> 2026/notes.txt
```

## Paths

Write `{name}` for one part of a path, and `{*name}` for the rest of it.
If a request fits both an exact path and one with a parameter, doorbell uses the exact path, even if you added it last.

For an unknown path, doorbell sends a 404 response, and for a known path with another method a 405, both without calling R.
`/books/` and `/books` are different paths.

Use `route_fallback()` to write your own page for unknown paths.

For any other method, or for several at once, use `route()`:

```r
router() |>
  route(c("GET", "POST"), "/echo", \(req) req$method())
```

## Parameters and queries

Values in `req$params` and `req$query` are strings, so convert them and check the result:

```r
read_count <- function(req) {
  n <- suppressWarnings(as.integer(req$query$n %||% "10"))
  if (length(n) != 1 || is.na(n)) {
    abort_request(400L, list(error = "`n` must be a whole number"))
  }
  n
}
```

If the client didn't send a value, you get `NULL`.
For a repeated key, as in `?tag=a&tag=b`, you get a vector of all the values.

## Bodies

The type of `req$body` depends on the `Content-Type` of the request:

| Content type | `req$body` |
| --- | --- |
| `application/json` | the R object |
| a form | a named list |
| `text/*` | a string |
| anything else | a raw vector |

For a body that isn't valid, such as broken JSON, doorbell sends a 400 response when you read `req$body`.
You still have to check the fields yourself:

```r
check_book <- function(body) {
  if (!is.list(body) || !is_string(body$title)) {
    abort_request(422L, list(error = "`title` must be text"))
  }
}

is_string <- function(x) is.character(x) && length(x) == 1
```

For a JSON array of numbers or strings, the body is a vector.
`$` fails on a vector, so check `is.list()` first.

A file in a form is a list of `name`, `type`, and `content`:

```r
read_rows <- function(req) {
  file <- req$body$data
  rows <- read.csv(text = rawToChar(file$content))
  list(file = file$name, rows = nrow(rows))
}

router() |>
  route_post("/rows", read_rows) |>
  serve(port = 8080)
```

```sh
printf 'x,y\n1,2\n3,4\n' > points.csv
curl localhost:8080/rows -F data=@points.csv
#> {"file":"points.csv","rows":2}
```

If somebody sends the form without choosing a file, `name` is `""` and `content` is empty.

To read another format, such as CSV sent as the whole body, use `register_content_type()`.

With `req$body`, the whole body is in memory.
For a large file, [read the upload in chunks](streams.md#large-uploads).

## Headers, cookies, and the rest

`req$header("user-agent")` is one header, and `req$cookies()` is a list of cookies.
See [request](../reference/request.md) for everything else.

## Split a large app

Give each part of the app its own router, and add it under a path:

```r
users <- router() |>
  route_get("/", \() list("ann", "ben")) |>
  route_get("/{id}", \(req) list(id = req$params$id))

router() |>
  route_get("/", "Home") |>
  nest_router("/users", users) |>
  serve(port = 8080)
```

```sh
curl localhost:8080/users
#> ["ann","ben"]
curl localhost:8080/users/7
#> {"id":"7"}
```
