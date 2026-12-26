# Coming from plumber

The same API in plumber, plumber2, and doorbell, and what works differently.

<div class="compare">

```r
# plumber, in plumber.R

#* @get /users/<id>
function(id) {
  list(id = id)
}

#* @get /search
function(q = "") {
  paste("Results for", q)
}

#* @post /sum
function(req) {
  list(total = sum(req$body$values))
}
```

```r
# doorbell, in app.R
library(doorbell)

router() |>
  route_get("/users/{id}", \(req) {
    list(id = req$params$id)
  }) |>
  route_get("/search", \(req) {
    paste("Results for", req$query$q)
  }) |>
  route_post("/sum", \(req) {
    list(total = sum(req$body$values))
  }) |>
  serve(port = 8080)
```

</div>

```sh
curl localhost:8080/users/7
#> {"id":"7"}
curl localhost:8080/sum -H 'content-type: application/json' -d '{"values": [1, 2, 3]}'
#> {"total":6}
```

In plumber, you write comments above your functions.
With doorbell, you pipe functions together and start the API with `Rscript app.R`.

## plumber2

In plumber2 you can also use functions, so the code is closer:

<div class="compare">

```r
# plumber2
library(plumber2)

api() |>
  api_get("/users/<id>", \(id) {
    list(id = id)
  }) |>
  api_run(port = 8080)
```

```r
# doorbell
library(doorbell)

router() |>
  route_get("/users/{id}", \(req) {
    list(id = req$params$id)
  }) |>
  serve(port = 8080)
```

</div>

You can keep a plumber2 API and [run it on doorbell](other-frameworks.md) with one line.
There is no such function for plumber, the older package.

## Find the function

| plumber | plumber2 | doorbell |
| --- | --- | --- |
| `@get /users/<id>` | `api_get("/users/<id>")` | `route_get("/users/{id}")` |
| arguments `id`, `q` | arguments `id`, `query` | `req$params$id`, `req$query$q` |
| `req$body` | `body` | `req$body` |
| `res$status <- 201` | `response$status <- 201L` | `response(x, status = 201L)` |
| `res$setHeader()` | `response$set_header()` | `set_header()` |
| `@filter` | header handlers | `layers` in a route |
| `@serializer csv` | `@serializer csv` | `register_content_type()`, then `response(x, content_type = "text/csv")` |
| `@serializer png` | `@serializer png` | [write the plot to a file](responses.md#files-and-plots) |
| `@assets ./www /` | `api_statics()` | `route_static("/", "www")` |
| `pr_mount()` | `api_add_route()` | `nest_router()` |
| `pr_set_error()` | | `set_error_handler()` |
| `pr_set_404()` | | `route_fallback()` |
| `pr_cookie()` | `api_session_cookie()` | `add_sessions()` |
| the Swagger page | the documentation page | `add_openapi()` |

## What works differently

- Write handlers with one argument, `req`, instead of an argument for each parameter.
  Read `id` from `req$params$id`, because `serve()` stops with an error for an argument `id`.
- Parameters are always strings, because there are no path types such as `<id:int>`.
  Convert values with `as.integer()` and check the result.
- In plumber, `list(a = 1L)` is sent as `{"a":[1]}`, and in doorbell as `{"a":1}`.
  Use `I(1L)` for an array.
- In plumber, the number `1` is sent as `1`, and in doorbell as `1.0`.
  Use `1L` for a whole number.
- In plumber, the row names of a data frame are sent as `_row`, and in doorbell they aren't sent.
  Add a column for them if you want to send them.
- In plumber, a filter runs for every request, and you call `forward()` to continue.
  In doorbell, you write a layer and return `NULL` to continue, or a `response()` to stop the request.
  To use a layer on several routes, put them in a router and pass it to `nest_router()`.
- If a handler fails, doorbell sends a plain 500 response.
  You can read the error message only in the R console.

## A filter as a layer

<div class="compare">

```r
# plumber

#* @filter auth
function(req, res) {
  if (is.null(req$HTTP_X_KEY)) {
    res$status <- 401
    return(list(error = "No key"))
  }
  plumber::forward()
}

#* @get /cars
function() head(mtcars, 1)
```

```r
# doorbell
library(doorbell)

auth <- function(req) {
  if (is.null(req$header("x-key"))) {
    abort_request(
      401L,
      list(error = "No key")
    )
  }
}

router() |>
  route_get(
    "/cars",
    \() head(mtcars, 1),
    layers = list(auth)
  ) |>
  serve(port = 8080)
```

</div>

```sh
curl localhost:8080/cars
#> {"error":"No key"}
```
