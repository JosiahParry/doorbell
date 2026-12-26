# Coming from plumber

``` r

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

``` r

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

``` sh
curl localhost:8080/users/7
#> {"id":"7"}
curl localhost:8080/sum -H 'content-type: application/json' -d '{"values": [1, 2, 3]}'
#> {"total":6}
```

plumber reads comments, and doorbell is plain R code that you pipe
together. `Rscript app.R` starts the API.

## plumber2

plumber2 also has functions, so the code is closer:

``` r

# plumber2
library(plumber2)

api() |>
  api_get("/users/<id>", \(id) {
    list(id = id)
  }) |>
  api_run(port = 8080)
```

``` r

# doorbell
library(doorbell)

router() |>
  route_get("/users/{id}", \(req) {
    list(id = req$params$id)
  }) |>
  serve(port = 8080)
```

You can keep a plumber2 API and [run it on
doorbell](https://josiahparry.github.io/doorbell/articles/other-frameworks.md)
with one line. plumber, the older package, has no such function in
doorbell.

## Find the function

| plumber | plumber2 | doorbell |
|----|----|----|
| `@get /users/<id>` | `api_get("/users/<id>")` | `route_get("/users/{id}")` |
| arguments `id`, `q` | arguments `id`, `query` | `req$params$id`, `req$query$q` |
| `req$body` | `body` | `req$body` |
| `res$status <- 201` | `response$status <- 201L` | `response(x, status = 201L)` |
| `res$setHeader()` | `response$set_header()` | [`set_header()`](https://josiahparry.github.io/doorbell/reference/set_header.md) |
| `@filter` | header handlers | `layers` in a route |
| `@serializer csv` | `@serializer csv` | [`register_content_type()`](https://josiahparry.github.io/doorbell/reference/register_content_type.md), then `response(x, content_type = "text/csv")` |
| `@serializer png` | `@serializer png` | [write the plot to a file](https://josiahparry.github.io/doorbell/articles/responses.html#files-and-plots) |
| `@assets ./www /` | [`api_statics()`](https://plumber2.posit.co/reference/api_assets.html) | `route_static("/", "www")` |
| `pr_mount()` | [`api_add_route()`](https://plumber2.posit.co/reference/api_add_route.html) | [`nest_router()`](https://josiahparry.github.io/doorbell/reference/nest_router.md) |
| `pr_set_error()` |  | [`set_error_handler()`](https://josiahparry.github.io/doorbell/reference/set_error_handler.md) |
| `pr_set_404()` |  | [`route_fallback()`](https://josiahparry.github.io/doorbell/reference/route_fallback.md) |
| `pr_cookie()` | [`api_session_cookie()`](https://plumber2.posit.co/reference/api_session_cookie.html) | [`add_sessions()`](https://josiahparry.github.io/doorbell/reference/add_sessions.md) |
| the Swagger page | the documentation page | [`add_openapi()`](https://josiahparry.github.io/doorbell/reference/add_openapi.md) |

## What works differently

- **Handlers name `req`, not each parameter.**
  [`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md)
  stops with an error if a handler asks for `id`, and says to write
  `req$params$id`.
- **Parameters are strings.** Paths have no types such as `<id:int>`.
  Convert values with
  [`as.integer()`](https://rdrr.io/r/base/integer.html) and check the
  result.
- **JSON has single values.** plumber writes `list(a = 1L)` as
  `{"a":[1]}`, and doorbell writes `{"a":1}`. Use `I(1L)` for an array.
- **Numbers keep their type.** plumber writes `1` as `1`, and doorbell
  writes `1.0`. Use `1L` for a whole number.
- **Data frames lose their row names.** plumber adds them as `_row`. Add
  a column if clients need them.
- **Filters are layers.** A plumber filter runs for every request and
  calls `forward()`. A layer returns `NULL` to go on, or a
  [`response()`](https://josiahparry.github.io/doorbell/reference/response.md)
  to stop the request. To cover several routes, put them in a router and
  give the layers to
  [`nest_router()`](https://josiahparry.github.io/doorbell/reference/nest_router.md).
- **Errors hide the message.** Clients get a plain 500 response, and the
  message appears in the R console.

## A filter as a layer

``` r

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

``` r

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

``` sh
curl localhost:8080/cars
#> {"error":"No key"}
```
