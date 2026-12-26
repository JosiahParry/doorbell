# chat.R

A chat page. The browser sends messages with ordinary POST requests, and an event channel broadcasts each one to every open page.

```r
# A chat page. The browser sends messages with ordinary POST requests, and an
# event channel broadcasts each one to every open page.
#
#   Rscript -e 'source(system.file("examples/chat.R", package = "doorbell"))'
#
# Open http://127.0.0.1:8080 in two windows.

library(doorbell)

page <- '<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Chat</title>
  <style>
    body { font-family: system-ui; max-width: 40rem; margin: 2rem auto; padding: 0 1rem; }
    li { overflow-wrap: anywhere; }
    form { display: flex; gap: .5rem; }
    input { flex: 1; padding: .4rem; }
  </style>
</head>
<body>
  <h1>Chat</h1>
  <ul id="messages"></ul>
  <form>
    <input name="text" autocomplete="off" required placeholder="Message">
    <button>Send</button>
  </form>
  <script>
    const list = document.querySelector("#messages");
    const form = document.querySelector("form");
    new EventSource("/events").addEventListener("message", (event) => {
      const item = document.createElement("li");
      item.textContent = event.data;
      list.append(item);
    });
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      const body = new URLSearchParams(new FormData(form));
      fetch("/messages", { method: "POST", body });
      form.reset();
    });
  </script>
</body>
</html>'

chat <- event_channel()

send_message <- function(req) {
  body <- req$body
  if (!is.list(body) || !rlang::is_string(body$text)) {
    abort_request(400L)
  }
  chat$publish(body$text)
  NULL
}

app <- router() |>
  route_get("/", response(page, content_type = "text/html")) |>
  route_get("/events", chat) |>
  route_post("/messages", send_message)

serve(app, port = 8080)
```

