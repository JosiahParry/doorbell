# Streams, WebSockets, and slow work

| Need | Use |
| --- | --- |
| the same event for many clients | `event_channel()` |
| events for one client | `stream_events()` |
| a large download, or lines of JSON | `stream_response()` |
| a large upload | `stream_request()` |
| messages in both directions | `route_websocket()` |
| one slow answer | a promise |

In the browser, read events with `new EventSource("/news")`, which connects again by itself.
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

Use the channel as the handler. You can add `layers` too.
Text is sent as it is, and other objects as JSON.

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

- Check `stream$is_open()` before each write, and stop the work when the client is gone.
- `stream$on_close()` runs when the client leaves or you close. Stop timers and models there.
- Close the stream with `stream$close()`. If the setup function returns a promise, as with `coro::async()`, the stream closes when that is done.
- Return `NULL` from a handler if there is nothing to send. After a 204, `EventSource` doesn't connect again.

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

## Large uploads

```r
save_upload <- coro::async(function(req, stream) {
  path <- tempfile()
  file <- file(path, "wb")
  on.exit(close(file))
  chunk <- await(stream$next_chunk())
  while (!is.null(chunk)) {
    writeBin(chunk, file)
    chunk <- await(stream$next_chunk())
  }
  "Received"
})

app <- router() |> route_put("/upload", stream_request(save_upload))
```

- `stream$next_chunk()` returns a promise of a raw vector of at most 1 MB, or of `NULL` after the last chunk. It is the only function on `stream`.
- The promise fails if the client leaves, so delete the incomplete file.
- `req$body` is `NULL`. Check the headers in `layers`, which run before the body arrives.
- Send the file as the whole body, not in a form: `fetch("/upload", { method: "PUT", body: file })`.
- It works for every method except `GET` and `HEAD`, and for `route_fallback()`.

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
Set `origins` to the address of your own site if you read a session in the handler.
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

- Pass every value that you use in `mirai()` by name, as in `mirai::mirai(f(n), f = f, n = n)`.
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
- Errors in the promise count as errors in the handler, so `set_error_handler()` applies.
- For work that runs for minutes, send a 202 with the id of a job. See `examples/jobs.R`.
