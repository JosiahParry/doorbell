# Create a router

Add routes with [`route()`](route.md), then start the app with [`serve()`](serve.md).
'Rust' matches each request to a route, and calls R only for routes with a
function handler.

## Usage

``` r
router()
```

## Value

A router.

## See Also

[`route()`](route.md), [`nest_router()`](nest_router.md), [`add_state()`](add_state.md), [`serve()`](serve.md)

## Examples

``` r
router() |>
  route_get("/", "Hello") |>
  route_get("/users/{id}", \(req) paste("user", req$params$id))
```
