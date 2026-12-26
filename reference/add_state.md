# Share values with every handler

Use `add_state()` for values that the whole app shares, such as a database
connection or a key. You get them as a named list in the `state` argument of
handlers and layers.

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

Handlers in routers you add with [`nest_router()`](nest_router.md) get the values too. If such a
router has its own value with the same name, they get that one.

## Value

The router, with the values added.

## Examples

``` r
router() |>
  add_state(cars = mtcars) |>
  route_get("/cars/{name}", \(req, state) state$cars[req$params$name, ])
```
