# Streams, WebSockets, and slow work

| Need | Use |
| --- | --- |
| the same event for many clients | `event_channel()` |
| events for one client | `stream_events()` |
| a large download, or lines of JSON | `stream_response()` |
| messages in both directions | `route_websocket()` |
| one slow answer | a promise |

A browser reads events with `new EventSource("/news")`, and connects again by itself.
Send messages to the server with ordinary `POST` requests.
WebSockets are for frequent messages in both directions.

## Channels

```r
news <- event_channel()

app <- router() |>
  route_get("/news", news) |>
  route_post("/news", \(req) {
    news$publish(req$body$text, event = "headline")
    NULL
  })
```

The channel is the handler. It takes `layers` too.
Text stays text, and other objects become JSON.

## Events for one client

```r
show_clock <- function() {
  stream_events(function(stream) {
    tick <- function() {
      if (stream$is_open()) {
        stream$send(format(Sys.time()), event = "tick")
        later::later(tick, 1)
      }
    }
    tick()
  })
}

app <- router() |> route_get("/clock", show_clock)
```

- Check `stream$is_open()` before each write, or the work goes on after the client leaves.
- `stream$on_close()` runs when the client leaves or you close. Stop timers and models there.
- Close the stream with `stream$close()`. A setup function that returns a promise, as `coro::async()` does, closes it by itself.
- A handler with nothing to send returns `NULL`. The 204 tells `EventSource` not to connect again.

## Large responses

```r
export_rows <- function() {
  stream_response(content_type = "application/x-ndjson", function(stream) {
    row <- 0L
    write_chunk <- function() {
      if (!stream$is_open()) {
        return()
      }
      # Wait for a slow client, or R's memory fills up.
      if (stream$buffered() < 1e6) {
        stream$write(sprintf("{\"row\":%d}\n", row + 1:1000))
        row <<- row + 1000L
      }
      if (row < 1e5) later::later(write_chunk) else stream$close()
    }
    write_chunk()
  })
}

app <- router() |> route_get("/rows", export_rows)
```

## WebSockets

```r
join_room <- function(ws, req) {
  ws$send(paste("Welcome to", req$params$room))
  ws$onMessage(\(binary, message) ws$send(message))
  ws$onClose(\() message("Somebody left"))
}

app <- router() |>
  route_websocket("/rooms/{room}", join_room, origins = "https://example.com")
```

A page on any site can open a WebSocket to your server and send your cookies.
Set `origins` to the address of your own site if the handler trusts a session.
A browser can't set headers on a WebSocket, so check the session in `layers`, not a token header.

To send to everybody in a room, keep each `ws` in a list and remove it in `ws$onClose()`, as `examples/websocket.R` does.

## Slow work

Compute in another process, and return the promise:

```r
mirai::daemons(2)

fit_model <- function() {
  mirai::mirai({
    Sys.sleep(1)
    list(slope = coef(lm(mpg ~ wt, data = mtcars))[["wt"]])
  })
}

app <- router() |> route_get("/model", fit_model)
```

- `mirai()` sees only what you pass to it by name, as in `mirai::mirai(f(n), f = f, n = n)`.
- To send results as they arrive, give `stream_events()` a `coro::async()` function:

```r
show_steps <- function() {
  stream_events(coro::async(function(stream) {
    for (i in 1:3) {
      step <- mirai::mirai({ Sys.sleep(0.2); i^2 }, i = i)
      result <- coro::await(step)
      if (!stream$is_open()) {
        return()
      }
      stream$send(result)
    }
  }))
}
```

- Call other APIs with `httr2::req_perform_promise()`, not `req_perform()`.
- An error in the promise goes to `set_error_handler()`.
- For work that takes minutes, answer 202 with the id of a job. See `examples/jobs.R`.
