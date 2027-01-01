# websocket.R

Rooms over WebSockets. Send a message to everyone in the same room.

```r
# Rooms over WebSockets. Send a message to everyone in the same room.
#
#   Rscript -e 'source(system.file("examples/websocket.R", package = "doorbell"))'
#
# In a browser console:
#
#   ws = new WebSocket("ws://127.0.0.1:8080/rooms/tea?name=ann")
#   ws.onmessage = (event) => console.log(event.data)
#   ws.send("hello")

library(doorbell)

rooms <- list()

tell_room <- function(room, text) {
  for (ws in rooms[[room]]) {
    ws$send(text)
  }
}

join_room <- function(ws, req) {
  room <- req$params$room
  name <- req$query$name %||% "someone"
  rooms[[room]] <<- c(rooms[[room]], ws)
  tell_room(room, paste(name, "joined"))

  ws$onMessage(\(binary, message) {
    if (!binary) tell_room(room, paste0(name, ": ", message))
  })
  ws$onClose(\() {
    rooms[[room]] <<- Filter(\(other) !identical(other, ws), rooms[[room]])
    tell_room(room, paste(name, "left"))
  })
}

app <- router() |>
  route_websocket("/rooms/{room}", join_room) |>
  route_get("/rooms", \() as.list(lengths(rooms)))

serve(app, port = 8080)
```

