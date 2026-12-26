# API documentation

Publish a page and an OpenAPI document that describe your routes.

```r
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

```sh
curl -s localhost:8080/openapi.json | grep -o '"summary":"[^"]*"'
#> "summary":"List cars"
#> "summary":"Add car"
```

[OpenAPI](https://www.openapis.org) is a standard format.
You can use other tools to create clients, tests, and forms from it.

## What is listed automatically

`add_openapi()` lists every route with its method, path, and path parameters.
The summary of a route is the name of its handler, so `list_cars` is shown as `List cars`.
Write handlers as named functions, because a lambda such as `\(req)` has no name.

Use `docs = FALSE` to leave a route out of the documentation.
Clients can still call it.

## Describe the rest with examples

`describe_route()` adds the query, the body, and the responses.
Write each as an example, which also sets the types: `1L` is an integer, `1` is a number, and a data frame is an array of objects.

You still have to check requests in your handler, because doorbell doesn't compare them with the description.
See [Routing and requests](routing.md) for how.

## Private documentation

Use the `layers` argument of `add_openapi()` to check who can read the page and the document:

```r
router() |>
  add_sessions() |>
  route_get("/cars", list_cars, layers = list(signed_in_only)) |>
  add_openapi("Cars", layers = list(signed_in_only))
```

`signed_in_only()` is the layer from [Sessions and sign-in](sessions.md).

The page loads its script from the internet.
Use `page = NULL` to serve the document alone.
