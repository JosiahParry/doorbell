# Run a function before every route below

`add_layer()` runs `layer` before the handler of each route that you add after
it. Routes above it stay as they are.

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

Layers run from top to bottom. The `layers` of a single [`route()`](route.md) run after them.

A layer also applies to what you add below it with [`nest_router()`](nest_router.md),
[`route_websocket()`](route_websocket.md), [`route_fallback()`](route_fallback.md), [`add_openapi()`](add_openapi.md), [`add_mcp()`](add_mcp.md) and
[`add_oidc()`](add_oidc.md). So write `add_oidc()` above a layer that sends visitors to the
sign-in page. A layer you add to a nested router stays in that router.

doorbell sends files and cached responses without calling R, so a layer can't
protect them. Write [`route_static()`](route_static.md) and routes with a `cache` above
`add_layer()`. Below it, they are an error.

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
