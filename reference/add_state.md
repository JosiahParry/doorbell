# Share values with every handler

`add_state()` stores values that the whole app shares, such as a database
connection or a key. A handler or layer that names a `state` argument
receives them as a named list.

## Usage

``` r
add_state(router, ...)
```

## Arguments

|          |                              |
|----------|------------------------------|
| `router` | A [`router()`](router.md). |
| `...`    | Named values.                |

## Details

Every request gets the same values. Read what differs between visitors, such
as the user, from the [request](request.md).

Routers you add with [`nest_router()`](nest_router.md) get the values too. If one of them has
its own value with the same name, its handlers get that one.

## Value

The router, with the values added.

## Examples

``` r
router() |>
  add_state(cars = mtcars) |>
  route_get("/cars/{name}", \(req, state) state$cars[req$params$name, ])
```
