# WebSocket connection

A server-side WebSocket connection, passed to an app's `onWSOpen`
function. Compatible with httpuv's `WebSocket` class.

## Public fields

- `handle`:

  The connection handle, or `NULL` once closed.

- `messageCallbacks`:

  Functions run on each message.

- `closeCallbacks`:

  Functions run when the connection closes.

- `request`:

  The Rook request environment that opened the connection.

## Methods

### Public methods

- [`WebSocket$new()`](#method-WebSocket-initialize)

- [`WebSocket$onMessage()`](#method-WebSocket-onMessage)

- [`WebSocket$onClose()`](#method-WebSocket-onClose)

- [`WebSocket$send()`](#method-WebSocket-send)

- [`WebSocket$close()`](#method-WebSocket-close)

- [`WebSocket$clone()`](#method-WebSocket-clone)

------------------------------------------------------------------------

### `WebSocket$new()`

Create a WebSocket. Not called directly; see
[`startServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md).

#### Usage

    WebSocket$new(handle, req)

#### Arguments

- `handle`:

  The connection handle.

- `req`:

  The Rook request environment that opened the connection.

------------------------------------------------------------------------

### `WebSocket$onMessage()`

Register a callback run for every received message, called as
`func(binary, message)`.

#### Usage

    WebSocket$onMessage(func)

#### Arguments

- `func`:

  A function.

------------------------------------------------------------------------

### `WebSocket$onClose()`

Register a callback run when the connection closes.

#### Usage

    WebSocket$onClose(func)

#### Arguments

- `func`:

  A function with no arguments.

------------------------------------------------------------------------

### `WebSocket$send()`

Send a message.

#### Usage

    WebSocket$send(message)

#### Arguments

- `message`:

  A raw vector (binary) or a string (text).

------------------------------------------------------------------------

### `WebSocket$close()`

Close the connection.

#### Usage

    WebSocket$close(code = 1000L, reason = "")

#### Arguments

- `code`:

  A WebSocket close code.

- `reason`:

  A short explanation.

------------------------------------------------------------------------

### `WebSocket$clone()`

The objects of this class are cloneable with this method.

#### Usage

    WebSocket$clone(deep = FALSE)

#### Arguments

- `deep`:

  Whether to make a deep clone.
