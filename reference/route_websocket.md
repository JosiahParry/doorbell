# Accept WebSocket connections

doorbell calls `handler` once per connection, with any of the arguments `ws`, a
[WebSocket](WebSocket.md), and those of a [`route()`](route.md) handler. `layers` run before the
connection opens, and can reject it.

## Usage

``` r
route_websocket(router, path, handler, origins = "*", layers = list())
```

## Arguments

|  |  |
|----|----|
| `router` | A [`router()`](router.md). |
| `path` | String. A path that starts with `/`. |
| `handler` | Function. Registers callbacks on `ws`. |
| `origins` | Character vector. Sites whose pages may connect, such as
`"https://example.com"`, or `"*"` for any. doorbell sends the others a 403
response, and always accepts clients that aren't browsers. |
| `layers` | List of functions that run before `handler`. |

## Details

A page on any site can open a WebSocket to your server, and the browser sends
your cookies with it. Set `origins` if you read a cookie in the handler.

## Value

The router, with the route added.

## Examples

``` r
router() |>
  route_websocket("/rooms/{room}", function(ws, req) {
    ws$send(paste("Welcome to", req$params$room))
    ws$onMessage(function(binary, message) ws$send(message))
  })
```
