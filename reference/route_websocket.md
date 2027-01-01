# Accept WebSocket connections

`handler` is called once per connection, with any of the arguments `ws`, a
[WebSocket](WebSocket.md), and those of a [`route()`](route.md) handler. Use `layers` to reject a connection
before it is opened.

## Usage

``` r
route_websocket(router, path, handler, origins = "*", layers = list())
```

## Arguments

|  |  |
|----|----|
| `router` | A [`router()`](router.md). |
| `path` | String. A path that starts with `/`. |
| `handler` | Function. Set callbacks on `ws` in it. |
| `origins` | Character vector. Sites whose pages may connect, such as
`"https://example.com"`, or `"*"` for any. Pages on other sites get a 403
response. Clients that aren't browsers are always accepted. |
| `layers` | List of functions to call before `handler`. |

## Details

People can open a WebSocket to your server from a page on any site, and their
cookies are sent with it. Set `origins` if you read a cookie in the handler.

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
