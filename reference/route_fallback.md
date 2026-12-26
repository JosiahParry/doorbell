# Answer requests that match no route

Without `route_fallback()`, 'Rust' sends a plain 404 response.

## Usage

``` r
route_fallback(router, handler)
```

## Arguments

|  |  |
|----|----|
| `router` | A [`router()`](router.md). |
| `handler` | Function. It can name the arguments a [`route()`](route.md) handler can. |

## Value

The router, with the handler added.

## Examples

``` r
router() |>
  route_get("/", "Hello") |>
  route_fallback(\(req) response(paste("No page at", req$path()), 404L))
```
