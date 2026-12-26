# Create a router

Add routes with
[`route()`](https://josiahparry.github.io/doorbell/reference/route.md),
then start the app with
[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md).
'Rust' matches each request to a route, and calls R only for routes with
a function handler.

## Usage

``` r
router()
```

## Value

A router.

## See also

[`route()`](https://josiahparry.github.io/doorbell/reference/route.md),
[`nest_router()`](https://josiahparry.github.io/doorbell/reference/nest_router.md),
[`add_state()`](https://josiahparry.github.io/doorbell/reference/add_state.md),
[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md)

## Examples

``` r
router() |>
  route_get("/", "Hello") |>
  route_get("/users/{id}", \(req) paste("user", req$params$id))
#> <router>
#>   GET    /  # fixed response
#>   GET    /users/{id}
```
