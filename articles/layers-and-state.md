# Layers and state

Check requests before a handler runs, and give handlers a database connection.

```r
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

```sh
curl localhost:8080/cars
#> 401 Unauthorized
curl localhost:8080/cars -H 'authorization: Bearer secret'
#> [{"cyl":4.0,"n":11},{"cyl":6.0,"n":7},{"cyl":8.0,"n":14}]
```

## Layers

`layers` are functions that run in order before the handler.
If a layer returns `NULL`, the request continues.
If it returns a `response()` or calls `abort_request()`, doorbell sends that and skips the rest.

Any other value is an error, so a mistake in a check can't let a request through.

A layer can store a value in `req` for the next layers and the handler:

```r
add_user <- function(req) {
  req$user <- find_user(req$header("authorization"))
  NULL
}

admins_only <- function(req) {
  if (!isTRUE(req$user$admin)) {
    response("Admins only", status = 403L)
  }
}
```

An assignment in R returns its value, so `add_user()` needs the `NULL` at the end.
You write `find_user()` yourself.

Layers also guard WebSockets and [event channels](streams.md).

To use the same layers on several routes, keep them in a list:

```r
members <- list(log_request, check_token)

router() |>
  route_get("/cars", count_cars, layers = members) |>
  route_delete("/cars", \() NULL, layers = members)
```

To protect a whole router, give the layers to `nest_router()`.
They run before each route's own layers:

```r
admin <- router() |>
  route_get("/users", list_users) |>
  route_delete("/users/{id}", delete_user, layers = list(admins_only))

router() |>
  nest_router("/admin", admin, layers = list(log_request, add_user))
```

A route can't have both `layers` and `cache`, because doorbell sends a cached response without calling R.
Files from `route_static()` don't use layers either.

## State

`add_state()` stores what the whole app needs: a connection, a model, a key.
Handlers and layers that name `state` receive it as a list.

Every request gets the same state, so keep what belongs to one visitor in the [session](sessions.md).

In a small app, it's fine for a handler to read a variable from the script.
Use state when handlers are in other files, or when tests need another database:

```r
app_with <- function(db) {
  router() |>
    add_state(db = db) |>
    route_get("/cars", count_cars)
}
```

State doesn't change while the app runs.
For a value that changes, such as a counter, store an environment:

```r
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

```sh
curl localhost:8080/visits
#> {"visits":1}
curl localhost:8080/visits
#> {"visits":2}
```

The counter is gone when R stops, and each copy of the app has its own, so keep anything important in a database.

## Requests from other sites

A browser blocks a page on one site from reading responses of another.
`allow_cors("https://example.com")` lets pages on that site call your API, for every route of the app.
