# Accept WebSocket connections

doorbell calls `handler` once per connection, with the arguments it
names: `ws`, a
[WebSocket](https://josiahparry.github.io/doorbell/reference/WebSocket.md),
and those a
[`route()`](https://josiahparry.github.io/doorbell/reference/route.md)
handler can name. `layers` run before the connection opens, and can
refuse it.

## Usage

``` r
route_websocket(router, path, handler, origins = "*", layers = list())
```

## Arguments

- router:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- path:

  String. A path that starts with `/`.

- handler:

  Function. Registers callbacks on `ws`.

- origins:

  Character vector. Sites whose pages may connect, such as
  `"https://example.com"`, or `"*"` for any. doorbell sends the others a
  403 response, and always accepts clients that aren't browsers.

- layers:

  List of functions that run before `handler`.

## Value

The router, with the route added.

## Details

Browsers let any site open a WebSocket to your server and send your
cookies with it. Set `origins` if a handler trusts a cookie.

## Examples

``` r
router() |>
  route_websocket("/rooms/{room}", function(ws, req) {
    ws$send(paste("Welcome to", req$params$room))
    ws$onMessage(function(binary, message) ws$send(message))
  })
#> <router>
#>   WS     /rooms/{room}
```
