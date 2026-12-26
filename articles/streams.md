# Streams and event channels

``` r

library(doorbell)

page <- '<!doctype html>
<title>Orders</title>
<h1>Orders</h1>
<ul></ul>
<script>
  const events = new EventSource("/events");
  events.addEventListener("order", (event) => {
    const item = document.createElement("li");
    item.textContent = JSON.parse(event.data).item;
    document.querySelector("ul").append(item);
  });
</script>'

orders <- event_channel()

add_order <- function(req) {
  orders$publish(list(item = req$body$item), event = "order")
  NULL
}

app <- router() |>
  route_get("/", response(page, content_type = "text/html")) |>
  route_get("/events", orders) |>
  route_post("/orders", add_order)

serve(app, port = 8080)
```

Open `http://127.0.0.1:8080` in two windows, and send an order:

``` sh
curl localhost:8080/orders -d item=tea
```

It appears in both.

## Which one to use

| You want to | Use |
|----|----|
| tell every client the same thing | [`event_channel()`](https://josiahparry.github.io/doorbell/reference/event_channel.md) |
| send one client its own events, such as progress | [`stream_events()`](https://josiahparry.github.io/doorbell/reference/stream_events.md) |
| send a large or endless response | [`stream_response()`](https://josiahparry.github.io/doorbell/reference/stream_response.md) |
| receive messages from the client too | [WebSockets](https://josiahparry.github.io/doorbell/articles/websockets.md) |

Prefer events over WebSockets if only the server sends. A browser
reconnects by itself, and the client can still send with ordinary
requests.

## Event channels

Pass the channel to a route instead of a function. `publish()` sends an
event to every client. R does that work once, and Rust delivers it,
whether there is one client or ten thousand.

You can publish from anywhere in the app: a handler, a timer, or the
console.

``` r

publish_time <- function() {
  orders$publish(format(Sys.time()), event = "time")
  later::later(publish_time, 1)
}
publish_time()
```

A client that falls more than 256 events behind misses the oldest ones.
`event_channel(capacity = 1000)` changes that number.

A channel doesn’t keep old events. A client sees what you publish after
it connects, so load the current values with an ordinary request first.

## Events for one client

[`stream_events()`](https://josiahparry.github.io/doorbell/reference/stream_events.md)
calls your function with a `stream` for that client:

``` r

show_progress <- function() {
  stream_events(function(stream) {
    step <- 0L
    work <- function() {
      if (!stream$is_open()) {
        return()
      }
      step <<- step + 1L
      stream$send(list(step = step), event = "progress")
      if (step < 3) later::later(work, 0.2) else stream$close()
    }
    work()
  })
}

router() |>
  route_get("/progress", show_progress) |>
  serve(port = 8080)
```

``` sh
curl -N localhost:8080/progress
#> event: progress
#> data: {"step":1}
#>
#> event: progress
#> data: {"step":2}
#>
#> event: progress
#> data: {"step":3}
#>
```

Never wait with [`Sys.sleep()`](https://rdrr.io/r/base/Sys.sleep.html)
in a stream, because it stops R for everybody. Schedule the next step
with [`later::later()`](https://later.r-lib.org/reference/later.html),
and stop when `stream$is_open()` is `FALSE`.

## Large responses

[`stream_response()`](https://josiahparry.github.io/doorbell/reference/stream_response.md)
sends bytes or text in parts, so R never keeps the whole response in
memory:

``` r

export_rows <- function() {
  stream_response(content_type = "text/csv", function(stream) {
    row <- 0
    write_rows <- function() {
      if (!stream$is_open()) {
        return()
      }
      if (stream$buffered() < 1e6) {
        stream$write(paste0(row + 1:1000, "\n", collapse = ""))
        row <<- row + 1000
      }
      if (row < 1e5) later::later(write_rows) else stream$close()
    }
    write_rows()
  })
}

router() |>
  route_get("/rows", export_rows) |>
  serve(port = 8080)
```

``` sh
curl -s localhost:8080/rows | wc -l | tr -d ' '
#> 100000
```

`stream$buffered()` counts the bytes that the client hasn’t received.
Without that check, a slow client fills the memory of the server.
