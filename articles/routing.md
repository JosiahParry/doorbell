# Routing and requests

``` r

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

``` sh
curl localhost:8080/shelves/poetry/books/12
#> {"shelf":"poetry","book":12}
curl 'localhost:8080/search?q=tea&limit=5'
#> {"text":"tea","limit":5}
curl localhost:8080/files/2026/notes.txt
#> 2026/notes.txt
```

## Paths

[name](https://github.com/christopherkenny/name) matches one part of a
path, and `{*name}` matches the rest of it. An exact path wins over one
with a parameter, whatever the order you add them in.

A path that matches no route gets a 404 response. A known path with
another method gets a 405 response. Neither uses R. `/books/` with a
slash at the end is another path than `/books`.

Use
[`route_fallback()`](https://josiahparry.github.io/doorbell/reference/route_fallback.md)
to write your own page for unknown paths.

Add a method that has no function of its own with
[`route()`](https://josiahparry.github.io/doorbell/reference/route.md),
which also accepts several methods:

``` r

router() |>
  route(c("GET", "POST"), "/echo", \(req) req$method())
```

## Parameters and queries

Values in `req$params` and `req$query` are strings. Convert them, and
check the result:

``` r

read_count <- function(req) {
  n <- suppressWarnings(as.integer(req$query$n %||% "10"))
  if (length(n) != 1 || is.na(n)) {
    abort_request(400L, list(error = "`n` must be a whole number"))
  }
  n
}
```

A missing name gives `NULL`. A repeated key such as `?tag=a&tag=b` gives
a longer vector.

## Bodies

The `Content-Type` of the request decides what `req$body` is:

| Content type       | `req$body`   |
|--------------------|--------------|
| `application/json` | the R object |
| a form             | a named list |
| `text/*`           | a string     |
| anything else      | a raw vector |

A body that doesn’t match its type gets a 400 response before your code
uses it. doorbell doesn’t check which fields a client sends, so check
the ones you need:

``` r

check_book <- function(body) {
  if (!is.list(body) || !is_string(body$title)) {
    abort_request(422L, list(error = "`title` must be text"))
  }
}

is_string <- function(x) is.character(x) && length(x) == 1
```

A JSON array of numbers or strings is a vector, and `$` fails on a
vector. [`is.list()`](https://rdrr.io/r/base/list.html) finds that
first.

A file in a form is a list of `name`, `type`, and `content`:

``` r

read_rows <- function(req) {
  file <- req$body$data
  rows <- read.csv(text = rawToChar(file$content))
  list(file = file$name, rows = nrow(rows))
}

router() |>
  route_post("/rows", read_rows) |>
  serve(port = 8080)
```

``` sh
printf 'x,y\n1,2\n3,4\n' > points.csv
curl localhost:8080/rows -F data=@points.csv
#> {"file":"points.csv","rows":2}
```

If somebody sends the form without choosing a file, `name` is `""` and
`content` is empty.

To read another format, such as CSV sent as the whole body, use
[`register_content_type()`](https://josiahparry.github.io/doorbell/reference/register_content_type.md).

## Headers, cookies, and the rest

`req$header("user-agent")` is one header, and `req$cookies()` is a list
of cookies.
[request](https://josiahparry.github.io/doorbell/reference/request.md)
lists everything else.

## Split a large app

Give each part of the app its own router, and add it under a path:

``` r

users <- router() |>
  route_get("/", \() list("ann", "ben")) |>
  route_get("/{id}", \(req) list(id = req$params$id))

router() |>
  route_get("/", "Home") |>
  nest_router("/users", users) |>
  serve(port = 8080)
```

``` sh
curl localhost:8080/users
#> ["ann","ben"]
curl localhost:8080/users/7
#> {"id":"7"}
```
