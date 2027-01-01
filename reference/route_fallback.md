# Respond to requests that match no route

Without `route_fallback()`, clients get a plain 404 response.

## Usage

``` r
route_fallback(router, handler)
```

## Arguments

|  |  |
|----|----|
| `router` | A [`router()`](router.md). |
| `handler` | Function, with the same arguments as a [`route()`](route.md) handler. |

## Value

The router, with the handler added.

## Examples

``` r
router() |>
  route_get("/", "Hello") |>
  route_fallback(\(req) response(paste("No page at", req$path()), 404L))
```
