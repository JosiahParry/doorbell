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

Run this in the console of a browser:

```js
const ws = new WebSocket("ws://127.0.0.1:8080/rooms/tea");
ws.onmessage = (event) => console.log(event.data);
ws.onopen = () => ws.send("The kettle is on");
//> The kettle is on
```

## When to use one

Use a WebSocket when the client and the server both send often, for example in a shared editor.
If only the server sends, use an [event channel](streams.md), because you write less code and publish each message once for all clients.

## The connection

doorbell calls the handler once for each connection.
In the handler, you set what happens next:

- `ws$onMessage(function(binary, message))` runs for each message.
  `message` is a string, or a raw vector if `binary` is `TRUE`.
- `ws$onClose(function())` runs when the client or the server closes the connection.
- `ws$send(message)` sends a string or a raw vector.
- `ws$close()` ends the connection.

Remove the connection from your list in `onClose()`, as `join_room()` does, or the list grows forever.

Send lists as JSON text:

```r
send_json <- function(ws, value) {
  ws$send(yyjsonr::write_json_str(value, auto_unbox = TRUE))
}
```

## Who can connect

A page on any site can open a WebSocket to your server, and the browser sends your cookies with it.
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

Layers run before the connection opens.
Return a response from a layer to reject the connection.

## Slow clients

`ws$send()` returns at once, and the message stays in memory until the client reads it.
Before you send a lot, check `ws$buffered()`, the number of bytes that the client hasn't read yet.
