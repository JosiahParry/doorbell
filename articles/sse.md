# Server-sent events

Server-sent events (SSE) let a server push messages to a browser over an
ordinary HTTP response that never ends. Browsers support them natively
through `EventSource`, they work through proxies, and they reconnect on
their own. They suit live dashboards, notifications, progress updates
and streaming text from a language model.

doorbell gives you two tools:

- [`sse()`](https://josiahparry.github.io/doorbell/reference/sse.md)
  streams events to one client, from R code you control.
- [`sse_channel()`](https://josiahparry.github.io/doorbell/reference/sse_channel.md)
  broadcasts the same events to any number of clients, and costs one
  call no matter how many are listening.

## One client: `sse()`

Return `sse(setup)` from a handler. doorbell sends the response headers,
then calls `setup(stream)`:

``` r

library(doorbell)

app <- router() |>
  route("GET", "/ticks", function(req) {
    sse(function(stream) {
      n <- 0
      tick <- function() {
        if (!stream$is_open()) return()
        n <<- n + 1
        stream$send(n, event = "tick", id = n)
        later::later(tick, 1)
      }
      tick()
      stream$on_close(function() message("client left"))
    })
  })

serve(app, port = 8080)
```

Sending never blocks: `stream$send()` hands the event to Rust and
returns. Schedule the next one with whatever you like, as long as it
runs on R’s event loop:
[`later::later()`](https://later.r-lib.org/reference/later.html), a
promise, or a
[`coro::async()`](https://coro.r-lib.org/reference/async.html) function.

| Method | Does |
|:---|:---|
| `stream$send(data, event, id, retry)` | Sends an event. `data` may contain newlines. |
| `stream$comment(text)` | Sends a comment, which clients ignore. |
| `stream$close()` | Ends the response. |
| `stream$is_open()` | `FALSE` once the client has gone or the stream is closed. |
| `stream$on_close(fn)` | Runs `fn` when the stream closes, for any reason. |

The stream stays open until you close it or the client disconnects. If
`setup` returns a promise, the stream closes when the promise settles,
which makes
[`coro::async()`](https://coro.r-lib.org/reference/async.html) functions
read naturally:

``` r

app <- router() |>
  route("GET", "/countdown", function(req) {
    sse(coro::async(function(stream) {
      for (i in 10:1) {
        stream$send(i)
        await(coro::async_sleep(1))
      }
      stream$send("liftoff", event = "done")
    }))
  })
```

While a stream is idle, Rust sends a keep-alive comment every 15 seconds
so proxies don’t drop the connection. A reconnecting client sends the id
of the last event it received; read it with
`req$header("last-event-id")`.

## Many clients: `sse_channel()`

When every client should get the same events, use a channel. Route to it
directly: subscribing happens in Rust and never involves R.

``` r

news <- sse_channel()

app <- router() |>
  route("GET", "/news", news)

server <- serve(app, port = 8080, block = FALSE)

news$publish("{\"headline\": \"hello\"}", event = "news")
news$subscribers()
```

`news$publish()` formats the event once and hands it to Rust, which
copies it to every subscriber on its own threads. In our tests a channel
delivered 100,000 events to 500 subscribers without losing any.

A client that falls more than `capacity` events behind (256 by default)
skips ahead to the newest events and receives a comment saying how many
it missed, so one slow client never holds up the rest.

## Sending and receiving: a chat with htmx

SSE carries messages from the server to the browser. To send in the
other direction, the browser makes ordinary requests.
[htmx](https://htmx.org) covers both: `hx-post` sends a form, and its
SSE extension swaps incoming events into the page, with no JavaScript of
your own.

``` r

chat <- sse_channel()

page <- '<!doctype html>
<script src="https://unpkg.com/htmx.org@2.0.4"></script>
<script src="https://unpkg.com/htmx-ext-sse@2.2.2"></script>
<div hx-ext="sse" sse-connect="/events">
  <ul sse-swap="message" hx-swap="beforeend"></ul>
</div>
<form hx-post="/send" hx-swap="none" hx-on::after-request="this.reset()">
  <input name="text" required> <button>Send</button>
</form>'

app <- router() |>
  route("GET", "/", fixed_response(page, type = "text/html; charset=utf-8")) |>
  route("GET", "/events", chat) |>
  route("POST", "/send", function(req) {
    text <- form_text(rawToChar(req$body()))   # parse "text=hello+world"
    chat$publish(paste0("<li>", escape_html(text), "</li>"), event = "message")
    http_response(NULL, status = 204L)
  })
```

Each message is a `POST` handled in R; R publishes one event and Rust
delivers it to every open page. The complete example, including
`form_text()` and `escape_html()`, ships with the package:

``` r

source(system.file("examples/chat.R", package = "doorbell"))
```

## Server-sent events in plumber2

On a plumber2 API running on doorbell (see
[`vignette("frameworks")`](https://josiahparry.github.io/doorbell/articles/frameworks.md)),
the `@sse` tag turns a route into an event stream. The handler receives
the stream first, then any plumber2 arguments it names:

``` r

#* @get /progress/<job>
#* @sse
function(stream, job) {
  stream$send(paste("started", job))
  stream$close()
}
```

In code, wrap the handler with
[`sse_handler()`](https://josiahparry.github.io/doorbell/reference/sse_upgrade.md):

``` r

library(plumber2)
doorbell::mask_plumber2()

news <- doorbell::sse_channel()

api() |>
  api_get("/progress", doorbell::sse_handler(function(stream, query) {
    stream$send(paste("started", query$job))
    stream$close()
  })) |>
  doorbell::api_channel("/news", news) |>
  api_run(port = 8080)
```

Inside any framework running on doorbell, `sse_upgrade(request, setup)`
starts a stream from the framework’s request object.
