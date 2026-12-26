# Document an API

`add_openapi()` serves an OpenAPI 3.1 document that describes the routes, and
a page to read it, made with [Scalar](https://scalar.com). doorbell writes
both when the server starts, so they include routes you add later and never
call R.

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

|           |                                                              |
|-----------|--------------------------------------------------------------|
| `router`  | A [`router()`](router.md).                                 |
| `title`   | String. The name of the API.                                 |
| `version` | String. The version of the API.                              |
| `path`    | String. Where to serve the document.                         |
| `page`    | String. Where to serve the page, or `NULL` for no page.      |
| `layers`  | List of functions that run before both, such as a check that 
             somebody is signed in.                                        |
| `...`     | Other fields of the document, such as `servers`.             |

## Details

The document contains the method, the path and the path parameters of every
[`route()`](route.md). The summary is the name of the handler: `list_tasks` is "List
tasks". Add the rest with [`describe_route()`](describe_route.md). Files, WebSockets and
[`route_fallback()`](route_fallback.md) aren't in it. Use `docs = FALSE` to leave out a route.

The page loads Scalar from the internet. The document doesn't.

## Value

The router.

## Examples

``` r
router() |>
  route_get("/cars", \() mtcars) |>
  add_openapi("Cars")
```
