# API documentation

``` r

library(doorbell)

list_cars <- function(req) {
  head(mtcars, as.integer(req$query$n %||% "10"))
}

add_car <- function(req) {
  response(req$body, status = 201L)
}

app <- router() |>
  route_get(
    "/cars",
    list_cars,
    docs = describe_route(
      description = "The first cars in the data.",
      query = list(n = 2L),
      responses = list("200" = head(mtcars, 1))
    )
  ) |>
  route_post(
    "/cars",
    add_car,
    docs = describe_route(
      body = list(name = "Fiat 128", mpg = 32.4),
      responses = list("201" = list(name = "Fiat 128", mpg = 32.4))
    )
  ) |>
  route_get("/health", "ok", docs = FALSE) |>
  add_openapi("Cars", version = "1.0.0")

serve(app, port = 8080)
```

Open `http://127.0.0.1:8080/docs` to read about the routes and try them.
The same description, for programs, is at `/openapi.json`:

``` sh
curl -s localhost:8080/openapi.json | grep -o '"summary":"[^"]*"'
#> "summary":"List cars"
#> "summary":"Add car"
```

[OpenAPI](https://www.openapis.org) is a standard format. Other tools
read it to create clients, tests, and forms.

## What doorbell knows by itself

[`add_openapi()`](https://josiahparry.github.io/doorbell/reference/add_openapi.md)
lists every route with its method, path, and path parameters. The name
of the handler becomes the summary, so `list_cars` becomes `List cars`.
Give handlers names, because a lambda such as `\(req)` has none.

Use `docs = FALSE` to leave a route out. It still works, so this doesn’t
protect it.

## Describe the rest with examples

[`describe_route()`](https://josiahparry.github.io/doorbell/reference/describe_route.md)
adds the query, the body, and the responses. Write each as an example,
and doorbell reads the types from it: `1L` is an integer, `1` is a
number, and a data frame is an array of objects.

The description doesn’t check requests. Your handler still has to do
that, and [Routing and
requests](https://josiahparry.github.io/doorbell/articles/routing.md)
shows how.

## Private documentation

Pass `layers` to
[`add_openapi()`](https://josiahparry.github.io/doorbell/reference/add_openapi.md)
to protect both the page and the document:

``` r

router() |>
  add_sessions() |>
  route_get("/cars", list_cars, layers = list(signed_in_only)) |>
  add_openapi("Cars", layers = list(signed_in_only))
```

`signed_in_only()` is the layer from [Sessions and
sign-in](https://josiahparry.github.io/doorbell/articles/sessions.md).

The page loads its script from the internet. Use `page = NULL` to serve
the document alone.
