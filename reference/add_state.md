# Share values with every handler

Use `add_state()` for values that you need in the whole app, such as a database
connection or a key. Read them from the `state` argument of handlers and layers, a
named list.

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

The values are the same for every request. Read what differs between visitors,
such as the user, from the [request](request.md).

You can also read the values in routers you add with [`nest_router()`](nest_router.md). If such a
router has its own value with the same name, you get that one there.

## Value

The router, with the values added.

## Examples

``` r
router() |>
  add_state(cars = mtcars) |>
  route_get("/cars/{name}", \(req, state) state$cars[req$params$name, ])
```
