# WebSockets

Keep a connection open and send messages both ways.

```r
library(doorbell)

rooms <- list()

tell_room <- function(room, text) {
  for (ws in rooms[[room]]) {
    ws$send(text)
  }
}

join_room <- function(ws, req) {
  room <- req$params$room
  rooms[[room]] <<- c(rooms[[room]], ws)

  ws$onMessage(function(binary, message) {
    tell_room(room, message)
  })
  ws$onClose(function() {
    rooms[[room]] <<- Filter(\(other) !identical(other, ws), rooms[[room]])
  })
}

app <- router() |>
  route_websocket("/rooms/{room}", join_room)

serve(app, port = 8080)
```

Run this in a browser console:

```js
const ws = new WebSocket("ws://127.0.0.1:8080/rooms/tea");
ws.onmessage = (event) => console.log(event.data);
ws.onopen = () => ws.send("The kettle is on");
//> The kettle is on
```

## When to use one

Use a WebSocket if the client and the server both send often, for example in a shared editor.
If only the server sends, use an [event channel](streams.md).

## The connection

The handler is called once for each connection.
Use these functions in it:

- `ws$onMessage(function(binary, message))`: handle each message.
  `message` is a string, or a raw vector if `binary` is `TRUE`.
- `ws$onClose(function())`: clean up after the connection is closed.
- `ws$send(message)`: send a string or a raw vector.
- `ws$close()`: close the connection.

Remove closed connections from your list in `onClose()`, as in `join_room()`.

Send lists as JSON text:

```r
send_json <- function(ws, value) {
  ws$send(yyjsonr::write_json_str(value, auto_unbox = TRUE))
}
```

## Who can connect

People can open a WebSocket to your server from a page on any site, and their cookies are sent with it.
If you read a cookie or a session in the handler, list the sites that can connect:

```r
router() |>
  add_sessions() |>
  route_websocket(
    "/rooms/{room}",
    join_room,
    origins = "https://example.com",
    layers = list(signed_in_only)
  )
```

`signed_in_only()` is the layer from [Sessions and sign-in](sessions.md).

Return a response from a layer to reject a connection before it is opened.

## Slow clients

Messages are kept in memory until the client reads them.
Before you send a lot, check `ws$buffered()`, the number of unread bytes.
