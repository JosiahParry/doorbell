# Convert a value to a response

doorbell calls `as_response()` on the value a
[`route()`](https://josiahparry.github.io/doorbell/reference/route.md)
handler returns. Write a method to return your own classes from
handlers.

## Usage

``` r
as_response(x, ...)
```

## Arguments

- x:

  Object to convert. Text and raw vectors become the body, `NULL`
  becomes an empty 204 response, 'htmltools' tags become HTML, and other
  lists and vectors become JSON.

- ...:

  Not used.

## Value

A
[`response()`](https://josiahparry.github.io/doorbell/reference/response.md)
object. Promises and streams don't change.

## Examples

``` r
as_response("hello")
#> <response 200>
#>   Content-Type: text/plain; charset=UTF-8
#> 
#> hello
as_response(head(mtcars, 2))
#> <response 200>
#>   Content-Type: application/json
#> 
#> [{"mpg":21.0,"cyl":6.0,"disp":160.0,"hp":110.0,"drat":3.9,"wt":2.62,"qsec":16.46,"vs":0.0,"am":1.0,"gear":4.0,"carb":4.0},{"mpg":21.0,"cyl":6.0,"disp":160.0,"hp":110.0,"drat":3.9,"wt":2.875,"qsec":17.02,"vs":0.0,"am":1.0,"gear":4.0,"carb":4.0}]

as_response.lm <- function(x, ...) response(as.list(coef(x)))
```
