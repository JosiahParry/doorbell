# Put a router under a path

`nest_router()` adds every route in `other` to `router`, with `path` in
front.

## Usage

``` r
nest_router(router, path, other, layers = list())
```

## Arguments

- router:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- path:

  String. The path to add in front, or `"/"` for none.

- other:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- layers:

  List of functions that run before every route in `other`, and before
  the route's own layers. A route with a `cache` and a directory of
  files can't have layers, so add those to `router`.

## Value

The router, with the routes added.

## Details

The routes keep what `other` has: its layers, state and error handler.
They also get those of `router`. If both routers have a value, the
routes see the one from `other`.

## Examples

``` r
users <- router() |>
  route_get("/", \() list("ann", "ben")) |>
  route_get("/{id}", \(req) list(id = req$params$id))

# Answers /users and /users/7
router() |> nest_router("/users", users)
#> <router>
#>   GET    /users
#>   GET    /users/{id}

# Every route in `users` needs the token
check_token <- function(req) {
  if (!identical(req$header("x-token"), "secret")) abort_request(401)
}
router() |> nest_router("/users", users, layers = list(check_token))
#> <router>
#>   GET    /users  # 1 layer
#>   GET    /users/{id}  # 1 layer
```
