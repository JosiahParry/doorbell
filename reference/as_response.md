# Convert a value to a response

doorbell calls `as_response()` on the value a [`route()`](route.md) handler returns.
Write a method to return your own classes from handlers.

## Usage

``` r
as_response(x, ...)
```

## Arguments

|  |  |
|----|----|
| `x` | Object to convert. Text and raw vectors become the body, `NULL`
becomes an empty 204 response, 'htmltools' tags become HTML, and other
lists and vectors become JSON. |
| `...` | Not used. |

## Value

A [`response()`](response.md) object. Promises and streams don't change.

## Examples

``` r
as_response("hello")
as_response(head(mtcars, 2))

as_response.lm <- function(x, ...) response(as.list(coef(x)))
```
