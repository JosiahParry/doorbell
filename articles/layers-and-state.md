# Layers and state

Check requests before a handler runs, and pass a database connection to handlers.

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

`layers` are functions to call in order before the handler.

Return `NULL` from a layer to continue.
Return a `response()`, or call `abort_request()`, to send that and skip the rest.
Any other value is an error.

Store a value in `req` for the next layers and the handler:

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

End `add_user()` with `NULL`, because the value of an assignment in R is the assigned object.
Write `find_user()` yourself.

You can also use layers for WebSockets and [event channels](streams.md).

Keep layers in a list to use them on several routes:

```r
members <- list(log_request, check_token)

router() |>
  route_get("/cars", count_cars, layers = members) |>
  route_delete("/cars", \() NULL, layers = members)
```

Pass layers to `nest_router()` to check every route of a router, before the route's own layers:

```r
admin <- router() |>
  route_get("/users", list_users) |>
  route_delete("/users/{id}", delete_user, layers = list(admins_only))

router() |>
  nest_router("/admin", admin, layers = list(log_request, add_user))
```

You can't use `layers` with `cache` or `route_static()`.

## State

Use `add_state()` to store values for the whole app, such as a connection, a model, or a key.
Read them from the `state` argument of handlers and layers.
Store values for one visitor in the [session](sessions.md).

Create the app in a function to test it with another database:

```r
app_with <- function(db) {
  router() |>
    add_state(db = db) |>
    route_get("/cars", count_cars)
}
```

You can't change state while the app runs.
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

The counter is reset when you restart R, and is separate in each copy of the app.
Store anything important in a database.

## Requests from other sites

Use `allow_cors("https://example.com")` to let pages on that site call your API.
Otherwise, scripts on other sites can't read your responses.
