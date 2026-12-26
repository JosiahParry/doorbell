# Answer requests that match no route

Without `route_fallback()`, 'Rust' sends a plain 404 response.

## Usage

``` r
route_fallback(router, handler)
```

## Arguments

- router:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- handler:

  Function. It can name the arguments a
  [`route()`](https://josiahparry.github.io/doorbell/reference/route.md)
  handler can.

## Value

The router, with the handler added.

## Examples

``` r
router() |>
  route_get("/", "Hello") |>
  route_fallback(\(req) response(paste("No page at", req$path()), 404L))
#> <router>
#>   GET    /  # fixed response
#>   *      any other path  # fallback
```
