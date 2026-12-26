# Document an API

`add_openapi()` serves an OpenAPI 3.1 document that describes the
routes, and a page to read it, made with [Scalar](https://scalar.com).
doorbell writes both when the server starts, so they include routes you
add later and never call R.

## Usage

``` r
add_openapi(
  router,
  title,
  version = "0.1.0",
  path = "/openapi.json",
  page = "/docs",
  layers = list(),
  ...
)
```

## Arguments

- router:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- title:

  String. The name of the API.

- version:

  String. The version of the API.

- path:

  String. Where to serve the document.

- page:

  String. Where to serve the page, or `NULL` for no page.

- layers:

  List of functions that run before both, such as a check that somebody
  is signed in.

- ...:

  Other fields of the document, such as `servers`.

## Value

The router.

## Details

The document has the method, the path and the path parameters of every
[`route()`](https://josiahparry.github.io/doorbell/reference/route.md).
The name of a handler becomes its summary: `list_tasks` is "List tasks".
Add the rest with
[`describe_route()`](https://josiahparry.github.io/doorbell/reference/describe_route.md).
Files, WebSockets and
[`route_fallback()`](https://josiahparry.github.io/doorbell/reference/route_fallback.md)
aren't in it. Use `docs = FALSE` to leave out a route.

The page loads Scalar from the internet. The document doesn't.

## Examples

``` r
router() |>
  route_get("/cars", \() mtcars) |>
  add_openapi("Cars")
#> <router>
#>   GET    /cars
#>   GET    /openapi.json  # fixed response
#>   GET    /docs  # fixed response
```
