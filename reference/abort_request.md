# Stop with an error response

Call `abort_request()` anywhere in a handler to stop it and send `body` with
an error status.

## Usage

``` r
abort_request(status, body = NULL)
```

## Arguments

|  |  |
|----|----|
| `status` | Integer. An HTTP status code from 400 to 599. |
| `body` | Any value [`as_response()`](as_response.md) converts. By default, the name of the
status. |

## Value

Never returns.

## Examples

``` r
find_user <- function(id) {
  users <- list(`1` = "ann")
  users[[id]] %||% abort_request(404L, list(error = "No such user"))
}
router() |> route_get("/users/{id}", \(req) find_user(req$params$id))
```
