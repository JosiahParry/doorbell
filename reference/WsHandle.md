# R's handle to a WebSocket connection.

R's handle to a WebSocket connection.

## Usage

``` r
WsHandle
```

## Methods

### Method `send_text`

Queue a text message. Returns `FALSE` if the connection is closed.

### Method `send_binary`

Queue a binary message. Returns `FALSE` if the connection is closed.

### Method `close`

Start the closing handshake.
