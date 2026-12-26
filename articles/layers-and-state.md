# Layers and state

``` r

library(doorbell)

db <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
DBI::dbWriteTable(db, "cars", mtcars)

log_request <- function(req) {
  message(req$method(), " ", req$path())
}

check_token <- function(req, state) {
  if (!identical(req$header("authorization"), paste("Bearer", state$token))) {
    abort_request(401L)
  }
}

count_cars <- function(state) {
  DBI::dbGetQuery(state$db, "SELECT cyl, count(*) AS n FROM cars GROUP BY cyl")
}

app <- router() |>
  add_state(db = db, token = Sys.getenv("API_TOKEN", "secret")) |>
  route_get("/health", "ok") |>
  route_get("/cars", count_cars, layers = list(log_request, check_token))

serve(app, port = 8080)
```

``` sh
curl localhost:8080/cars
#> 401 Unauthorized
curl localhost:8080/cars -H 'authorization: Bearer secret'
#> [{"cyl":4.0,"n":11},{"cyl":6.0,"n":7},{"cyl":8.0,"n":14}]
```

## Layers

`layers` are functions that run in order before the handler. A layer
that returns a
[`response()`](https://josiahparry.github.io/doorbell/reference/response.md),
or calls
[`abort_request()`](https://josiahparry.github.io/doorbell/reference/abort_request.md),
stops the request there. doorbell ignores any other value, so a layer
that only logs needs no
[`return()`](https://rdrr.io/r/base/function.html).

Layers also guard WebSockets and [event
channels](https://josiahparry.github.io/doorbell/articles/streams.md).

To use the same layers on several routes, keep them in a list:

``` r

members <- list(log_request, check_token)

router() |>
  route_get("/cars", count_cars, layers = members) |>
  route_delete("/cars", \() NULL, layers = members)
```

A route can’t have both `layers` and `cache`, because doorbell sends a
cached response without calling R. Files from
[`route_static()`](https://josiahparry.github.io/doorbell/reference/route_static.md)
don’t use layers either.

## State

[`add_state()`](https://josiahparry.github.io/doorbell/reference/add_state.md)
stores what the whole app needs: a connection, a model, a key. Handlers
and layers that name `state` receive it as a list.

State is the same for every request. What belongs to one visitor goes in
the
[session](https://josiahparry.github.io/doorbell/articles/sessions.md).

A handler can also read a variable from the script, and in a small app
that is fine. Use state when handlers are in other files, or when tests
need another database:

``` r

app_with <- function(db) {
  router() |>
    add_state(db = db) |>
    route_get("/cars", count_cars)
}
```

State doesn’t change while the app runs. For a value that changes, such
as a counter, store an environment:

``` r

counter <- new.env()
counter$n <- 0L

count_visit <- function(state) {
  state$counter$n <- state$counter$n + 1L
  list(visits = state$counter$n)
}

router() |>
  add_state(counter = counter) |>
  route_get("/visits", count_visit) |>
  serve(port = 8080)
```

``` sh
curl localhost:8080/visits
#> {"visits":1}
curl localhost:8080/visits
#> {"visits":2}
```

R loses the counter when it stops, and each copy of the app has its own.
Keep what matters in a database.

## Requests from other sites

A browser blocks a page on one site from reading responses of another.
`allow_cors("https://example.com")` lets pages on that site call your
API, for every route of the app.
