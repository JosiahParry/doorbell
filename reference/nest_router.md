# Put a router under a path

Use `nest_router()` to add every route in `other` to `router`, with `path` in
front.

## Usage

``` r
nest_router(router, path, other, layers = list())
```

## Arguments

|  |  |
|----|----|
| `router` | A [`router()`](router.md). |
| `path` | String. The path to add in front, or `"/"` for none. |
| `other` | A [`router()`](router.md). |
| `layers` | List of functions to call before every route in `other`, and
before the route's own layers. You can't use layers for a route with a `cache`
or a directory of files, so add those to `router`. |

## Details

The layers, state and error handler of both routers apply to the routes in
`other`. If both routers have a value with the same name, handlers in `other` get
the one from `other`.

## Value

The router, with the routes added.

## Examples

``` r
users <- router() |>
  route_get("/", \() list("ann", "ben")) |>
  route_get("/{id}", \(req) list(id = req$params$id))

# Answers /users and /users/7
router() |> nest_router("/users", users)

# Every route in `users` needs the token
check_token <- function(req) {
  if (!identical(req$header("x-token"), "secret")) abort_request(401)
}
router() |> nest_router("/users", users, layers = list(check_token))
```
