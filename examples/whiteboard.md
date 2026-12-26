# whiteboard.R

A shared whiteboard. Every line you draw goes over a WebSocket to R, which sends it to the other people on the board.

```r
# A shared whiteboard. Every line you draw goes over a WebSocket to R, which
# sends it to the other people on the board.
#
#   Rscript -e 'source(system.file("examples/whiteboard.R", package = "doorbell"))'
#
# Open http://127.0.0.1:8080 in two windows and draw in one of them.

library(doorbell)

# doorbell closes a connection that sends a larger message.
options(doorbell.max_body_bytes = 1e4)

page <- '<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Whiteboard</title>
  <style>
    body { font-family: system-ui; max-width: 60rem; margin: 0 auto; padding: 1rem; }
    header { display: flex; align-items: center; justify-content: space-between; }
    h1 { font-size: 1.5rem; }
    canvas {
      width: 100%; border: 1px solid #d4d4d8; border-radius: .5rem;
      background: white; cursor: crosshair; touch-action: none;
    }
  </style>
</head>
<body>
  <header><h1>Whiteboard</h1><span id="people"></span></header>
  <canvas width="1200" height="800"></canvas>
  <script>
    const canvas = document.querySelector("canvas");
    const pen = canvas.getContext("2d");
    const hue = Math.floor(Math.random() * 360);
    const scheme = location.protocol === "https:" ? "wss" : "ws";
    const socket = new WebSocket(`${scheme}://${location.host}/board`);

    const draw = ([x1, y1, x2, y2, hue]) => {
      pen.strokeStyle = `hsl(${hue} 70% 45%)`;
      pen.lineWidth = 4;
      pen.lineCap = "round";
      pen.beginPath();
      pen.moveTo(x1, y1);
      pen.lineTo(x2, y2);
      pen.stroke();
    };

    socket.onmessage = (event) => {
      const message = JSON.parse(event.data);
      if (message.people) {
        document.querySelector("#people").textContent =
          `People here: ${message.people}`;
      }
      (message.lines ?? []).forEach(draw);
    };

    socket.onclose = () => {
      document.querySelector("#people").textContent =
        "Disconnected. Reload the page.";
    };

    let last = null;
    const place = (event) => [
      Math.round((event.offsetX * canvas.width) / canvas.clientWidth),
      Math.round((event.offsetY * canvas.height) / canvas.clientHeight),
    ];
    canvas.onpointerdown = (event) => {
      canvas.setPointerCapture(event.pointerId);
      last = place(event);
    };
    canvas.onpointermove = (event) => {
      if (!last || socket.readyState !== WebSocket.OPEN) return;
      const next = place(event);
      const line = [...last, ...next, hue];
      draw(line);
      socket.send(JSON.stringify(line));
      last = next;
    };
    canvas.onpointerup = canvas.onpointercancel = () => (last = null);
  </script>
</body>
</html>'

people <- list()
lines <- list()

send_json <- function(ws, value) {
  ws$send(yyjsonr::write_json_str(value, auto_unbox = TRUE))
}

tell_everyone <- function(value, except = NULL) {
  for (ws in people) {
    # Skip somebody whose connection can't keep up.
    if (!identical(ws, except) && ws$buffered() < 1e6) send_json(ws, value)
  }
}

# A line is x1, y1, x2, y2, and a hue. Anything else is not from the page.
read_line <- function(message) {
  line <- tryCatch(yyjsonr::read_json_str(message), error = \(e) NULL)
  if (is.numeric(line) && length(line) == 5 && all(is.finite(line))) line
}

join_board <- function(ws) {
  people <<- c(people, ws)
  send_json(ws, list(lines = lines))
  tell_everyone(list(people = length(people)))

  ws$onMessage(\(binary, message) {
    line <- if (!binary) read_line(message)
    if (!is.null(line)) {
      lines <<- tail(c(lines, list(line)), 5000)
      tell_everyone(list(lines = list(line)), except = ws)
    }
  })
  ws$onClose(\() {
    people <<- Filter(\(other) !identical(other, ws), people)
    tell_everyone(list(people = length(people)))
  })
}

app <- router() |>
  route_get("/", response(page, content_type = "text/html")) |>
  route_websocket("/board", join_board)

serve(app, port = 8080)
```

