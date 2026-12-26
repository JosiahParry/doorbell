# Answer when a handler fails

`set_error_handler()` chooses the response to an error in a handler or a
layer. Without it, doorbell logs the error and sends a plain 500
response that doesn't include the message.

## Usage

``` r
set_error_handler(router, handler)
```

## Arguments

- router:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- handler:

  Function. It can name `req`, `state` and `error`, the R condition, and
  returns what a
  [`route()`](https://josiahparry.github.io/doorbell/reference/route.md)
  handler can.

## Value

The router, with the handler set.

## Details

It covers every route in the router, and those of routers you add with
[`nest_router()`](https://josiahparry.github.io/doorbell/reference/nest_router.md)
unless they have their own. It doesn't run for
[`abort_request()`](https://josiahparry.github.io/doorbell/reference/abort_request.md),
or for a path that matches no route, which
[`route_fallback()`](https://josiahparry.github.io/doorbell/reference/route_fallback.md)
answers.

If the function fails, doorbell logs both errors. The client gets the
plain 500.

## Examples

``` r
show_error <- function(req, error) {
  message(req$path(), ": ", conditionMessage(error))
  response(list(error = "Something broke"), status = 500L)
}

router() |>
  route_get("/", \() stop("Out of tea")) |>
  set_error_handler(show_error)
#> <router>
#>   GET    /
#>   + error handler
```
