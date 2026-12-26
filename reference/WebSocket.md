# WebSocket connections

[`route_websocket()`](https://josiahparry.github.io/doorbell/reference/route_websocket.md)
and the `onWSOpen` function of an 'httpuv' app receive a `WebSocket`,
which replaces the 'httpuv' class of the same name.

## Value

A `WebSocket` object.

## Public fields

- `handle`:

  The connection handle, or `NULL` after you close it.

- `messageCallbacks`:

  Functions to run on each message.

- `closeCallbacks`:

  Functions to run when the connection closes.

- `request`:

  The
  [request](https://josiahparry.github.io/doorbell/reference/request.md),
  or the Rook environment in an 'httpuv' app.

## Methods

### Public methods

- [`WebSocket$new()`](#method-WebSocket-initialize)

- [`WebSocket$onMessage()`](#method-WebSocket-onMessage)

- [`WebSocket$onClose()`](#method-WebSocket-onClose)

- [`WebSocket$send()`](#method-WebSocket-send)

- [`WebSocket$buffered()`](#method-WebSocket-buffered)

- [`WebSocket$close()`](#method-WebSocket-close)

- [`WebSocket$clone()`](#method-WebSocket-clone)

------------------------------------------------------------------------

### `WebSocket$new()`

Create a WebSocket. doorbell calls this for you.

#### Usage

    WebSocket$new(handle, req)

#### Arguments

- `handle`:

  The connection handle.

- `req`:

  The request that opened the connection.

------------------------------------------------------------------------

### `WebSocket$onMessage()`

Register a function to run for every message.

#### Usage

    WebSocket$onMessage(func)

#### Arguments

- `func`:

  Function. Receives `binary`, which is `TRUE` for a raw vector, and
  `message`.

------------------------------------------------------------------------

### `WebSocket$onClose()`

Register a function to run when the connection closes.

#### Usage

    WebSocket$onClose(func)

#### Arguments

- `func`:

  Function without arguments.

------------------------------------------------------------------------

### `WebSocket$send()`

Queue a message and return at once.

#### Usage

    WebSocket$send(message)

#### Arguments

- `message`:

  A string, or a raw vector for a binary message.

------------------------------------------------------------------------

### `WebSocket$buffered()`

Count the bytes that the client hasn't taken yet.

#### Usage

    WebSocket$buffered()

------------------------------------------------------------------------

### `WebSocket$close()`

Close the connection.

#### Usage

    WebSocket$close(code = 1000L, reason = "")

#### Arguments

- `code`:

  Integer. A WebSocket close code.

- `reason`:

  String. A short explanation for the client.

------------------------------------------------------------------------

### `WebSocket$clone()`

The objects of this class are cloneable with this method.

#### Usage

    WebSocket$clone(deep = FALSE)

#### Arguments

- `deep`:

  Whether to make a deep clone.

## Examples

``` r
router() |>
  route_websocket("/echo", function(ws) {
    ws$onMessage(function(binary, message) ws$send(message))
    ws$onClose(function() message("Client left"))
  })
#> <router>
#>   WS     /echo
```
