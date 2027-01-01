# Respond when a handler fails

Use `set_error_handler()` to choose the response to an error in a handler or a
layer. Without it, clients get a plain 500 response without the message, and the
error is logged.

## Usage

``` r
set_error_handler(router, handler)
```

## Arguments

|  |  |
|----|----|
| `router` | A [`router()`](router.md). |
| `handler` | Function, with any of the arguments `req`, `state` and `error`,
the R condition. Return what you can return from a [`route()`](route.md) handler. |

## Details

It applies to every route in the router, and in routers you add with
[`nest_router()`](nest_router.md) unless they have their own. It isn't used for [`abort_request()`](abort_request.md),
or for a path that matches no route. For that, use [`route_fallback()`](route_fallback.md).

If the function fails too, clients get the plain 500, and both errors are logged.

## Value

The router, with the handler set.

## Examples

``` r
show_error <- function(req, error) {
  message(req$path(), ": ", conditionMessage(error))
  response(list(error = "Something broke"), status = 500L)
}

router() |>
  route_get("/", \() stop("Out of tea")) |>
  set_error_handler(show_error)
```
