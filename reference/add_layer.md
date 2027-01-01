# Call a function before every route below

Use `add_layer()` to call `layer` before the handler of each route that you add
after it. Routes above it aren't affected.

## Usage

``` r
add_layer(router, layer)
```

## Arguments

|  |  |
|----|----|
| `router` | A [`router()`](router.md). |
| `layer` | Function. See the section about layers in [`route()`](route.md). |

## Details

Layers are called from top to bottom, and then the `layers` of a single [`route()`](route.md).

A layer also applies to what you add below it with [`nest_router()`](nest_router.md),
[`route_websocket()`](route_websocket.md), [`route_fallback()`](route_fallback.md), [`add_openapi()`](add_openapi.md), [`add_mcp()`](add_mcp.md) and
[`add_oidc()`](add_oidc.md). So write `add_oidc()` above a layer that redirects visitors to the
sign-in page. A layer that you add to a nested router applies only to that router.

You can't protect files and cached responses with a layer, because they are sent
without R. Write [`route_static()`](route_static.md) and routes with a `cache` above `add_layer()`.
Below it, they are an error.

## Value

The router. The layer applies to what you add next.

## Examples

``` r
log_request <- function(req) message(req$method(), " ", req$path())

check_token <- function(req) {
  if (!identical(req$header("authorization"), "Bearer secret")) {
    abort_request(401L)
  }
}

router() |>
  route_get("/health", "ok") |>
  add_layer(log_request) |>
  route_get("/", "Hello") |>
  add_layer(check_token) |>
  route_get("/cars", \() mtcars)
```
