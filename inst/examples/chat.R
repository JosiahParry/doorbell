# A live chat in one file: htmx sends messages with ordinary POSTs, and a
# broadcast channel pushes each one to every open page as a server-sent event.
#
#   Rscript -e 'source(system.file("examples/chat.R", package = "doorbell"))'
#
# then open http://127.0.0.1:8080 in two browser windows.

library(doorbell)

chat <- sse_channel()

page <- '<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>doorbell chat</title>
  <script src="https://unpkg.com/htmx.org@2.0.4"></script>
  <script src="https://unpkg.com/htmx-ext-sse@2.2.2"></script>
  <style>
    body { font-family: system-ui, sans-serif; max-width: 40rem; margin: 2rem auto; padding: 0 1rem; }
    ul { list-style: none; padding: 0; }
    li { padding: .25rem 0; border-bottom: 1px solid #eee; }
    form { display: flex; gap: .5rem; }
    input { flex: 1; padding: .4rem; }
  </style>
</head>
<body>
  <h1>Chat</h1>
  <div hx-ext="sse" sse-connect="/events">
    <ul id="messages" sse-swap="message" hx-swap="beforeend"></ul>
  </div>
  <form hx-post="/send" hx-swap="none" hx-on::after-request="this.reset()">
    <input name="text" autocomplete="off" required placeholder="Say something">
    <button>Send</button>
  </form>
</body>
</html>'

escape_html <- function(x) {
  x <- gsub("&", "&amp;", x, fixed = TRUE)
  x <- gsub("<", "&lt;", x, fixed = TRUE)
  gsub(">", "&gt;", x, fixed = TRUE)
}

# htmx posts the form URL-encoded: text=hello+world
form_text <- function(body) {
  fields <- strsplit(strsplit(body, "&", fixed = TRUE)[[1]], "=", fixed = TRUE)
  for (f in fields) {
    if (f[1] == "text" && length(f) == 2) {
      return(decodeURIComponent(gsub("+", " ", f[2], fixed = TRUE)))
    }
  }
  ""
}

app <- router() |>
  route("GET", "/", fixed_response(page, type = "text/html; charset=utf-8")) |>
  route("GET", "/events", chat) |>
  route("POST", "/send", function(req) {
    text <- form_text(rawToChar(req$body()))
    if (nzchar(text)) {
      chat$publish(
        paste0("<li>", escape_html(text), "</li>"),
        event = "message"
      )
    }
    http_response(NULL, status = 204L)
  })

serve(app, port = 8080)
