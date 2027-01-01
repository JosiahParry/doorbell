# Convert a value to a response

`as_response()` is called on the value you return from a [`route()`](route.md) handler. Write
a method to return your own classes from handlers.

## Usage

``` r
as_response(x, ...)
```

## Arguments

|  |  |
|----|----|
| `x` | Object to convert. Text and raw vectors are sent as they are, `NULL`
as an empty 204 response, 'htmltools' tags as HTML, and other lists and
vectors as JSON. |
| `...` | Not used. |

## Value

A [`response()`](response.md) object. Promises and streams don't change.

## Examples

``` r
as_response("hello")
as_response(head(mtcars, 2))

as_response.lm <- function(x, ...) response(as.list(coef(x)))
```
