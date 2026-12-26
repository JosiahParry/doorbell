# Share values with every handler

`add_state()` stores values that the whole app shares, such as a
database connection or a key. A handler or layer that names a `state`
argument receives them as a named list.

## Usage

``` r
add_state(router, ...)
```

## Arguments

- router:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- ...:

  Named values.

## Value

The router, with the values added.

## Details

Every request sees the same values. Compute what differs between
visitors, such as the user, from the
[request](https://josiahparry.github.io/doorbell/reference/request.md).

Routers you add with
[`nest_router()`](https://josiahparry.github.io/doorbell/reference/nest_router.md)
get the values too, and their own come first.

## Examples

``` r
router() |>
  add_state(cars = mtcars) |>
  route_get("/cars/{name}", \(req, state) state$cars[req$params$name, ])
#> <router>
#>   GET    /cars/{name}
#>   + state: cars
```
