# Streams and event channels

Send events to browsers as they happen, and send or receive large files in parts.

```r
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

```sh
curl localhost:8080/orders -d item=tea
```

You see the order in both windows.

## Which one to use

| You want to | Use |
| --- | --- |
| tell every client the same thing | `event_channel()` |
| send one client its own events, such as progress | `stream_events()` |
| send a large or endless response | `stream_response()` |
| receive a large upload | `stream_request()` |
| receive messages from the client too | [WebSockets](websockets.md) |

If only the server sends, use events instead of WebSockets.
You don't have to write code to reconnect, and clients can still send ordinary requests.

## Event channels

Pass the channel to a route instead of a function.
Call `publish()` in a handler, a timer, or the console to send an event to every client:

```r
publish_time <- function() {
  orders$publish(format(Sys.time()), event = "time")
  later::later(publish_time, 1)
}
publish_time()
```

Clients that are more than 256 events behind miss the oldest ones.
Change that number with `event_channel(capacity = 1000)`.

Clients get only what you publish after they connect.
Load the current values with an ordinary request first.

## Events for one client

Pass an async function to `stream_events()`, and send events with its argument `stream`:

```r
show_progress <- function() {
  stream_events(coro::async(function(stream) {
    for (step in 1:3) {
      await(stream$send(list(step = step), event = "progress"))
      await(coro::async_sleep(0.2))
    }
  }))
}

router() |>
  route_get("/progress", show_progress) |>
  serve(port = 8080)
```

```sh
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

Replace the sleep with your own work.
Never call `Sys.sleep()` in a stream, because it blocks R.

Return from the function to end the response.
If the client leaves first, `await(stream$send())` is an error and the function is stopped.
Use `on.exit()` to close files or connections.

## Large responses

Use `stream_response()` to send a response in parts, without having all of it in memory.
Pass `stream$send_chunks()` a function that returns the next part, and `NULL` after the last one:

```r
export_rows <- function() {
  stream_response(content_type = "text/csv", function(stream) {
    row <- 0L
    stream$send_chunks(function() {
      if (row < 100000L) {
        row <<- row + 1000L
        paste0(row - 999:0, "\n")
      }
    })
  })
}

router() |>
  route_get("/rows", export_rows) |>
  serve(port = 8080)
```

```sh
curl -s localhost:8080/rows | wc -l | tr -d ' '
#> 100000
```

Return text or a raw vector to send it as it is, and any other object to send a line of JSON.

While 2 MB wait for a slow client, `send_chunks()` is paused and R is free for other requests.
If the client leaves, it is stopped.

To send a file, read it in chunks of about 1 MB, and close it in `stream$on_close()`:

```r
send_file <- function() {
  stream_response(function(stream) {
    file <- file("big.bin", "rb")
    stream$on_close(\() close(file))
    stream$send_chunks(\() readBin(file, "raw", 1e6))
  })
}
```

For a file that doesn't change, use [`route_static()`](static-files.md) instead.

## Results as they are ready

If each part needs slow work, write an async function and send each part with `await(stream$send())`.
Here, you fit three models in another R process, and send each result as soon as it is ready:

```r
library(mirai)

daemons(1)

fit_models <- function() {
  stream_response(
    content_type = "application/x-ndjson",
    coro::async(function(stream) {
      for (cyl in c(4L, 6L, 8L)) {
        slope <- await(mirai(
          {
            Sys.sleep(0.5)
            cars <- mtcars[mtcars$cyl == cyl, ]
            coef(lm(mpg ~ wt, data = cars))[["wt"]]
          },
          cyl = cyl
        ))
        await(stream$send(list(cylinders = cyl, slope = round(slope, 2))))
      }
    })
  )
}

router() |>
  route_get("/models", fit_models) |>
  serve(port = 8080)
```

```sh
curl -N localhost:8080/models
#> {"cylinders":4,"slope":-5.65}
#> {"cylinders":6,"slope":-2.78}
#> {"cylinders":8,"slope":-2.19}
```

R is free for other requests during each `await()`.
Always write `await()` in front of `stream$send()`, or all the data for a slow client is kept in memory.

Return from the function to end the response.
Put your clean-up in `on.exit()`, which also runs if the client leaves.

| The next part | Use |
| --- | --- |
| is ready when you ask for it, as in a file or a query | `stream$send_chunks()` |
| needs a promise, as from `mirai()`, httr2 or a language model | `await(stream$send())` |

Use `send_chunks()` for files and rows, because each `await()` costs about 0.2 ms.

## Large uploads

By default, the whole body is in memory before your handler is called.
Wrap the handler in `stream_request()` to read the body in chunks of at most 1 MB instead:

```r
save_upload <- coro::async(function(req, stream) {
  size <- as.numeric(req$header("content-length") %||% NA)
  received <- 0
  file <- file("upload.bin", "wb")
  on.exit(close(file))
  chunk <- await(stream$next_chunk())
  while (!is.null(chunk)) {
    writeBin(chunk, file)
    received <- received + length(chunk)
    message(round(100 * received / size), "%")
    chunk <- await(stream$next_chunk())
  }
  "Received"
})

router() |>
  route_put("/upload", stream_request(save_upload)) |>
  serve(port = 8080)
```

```sh
head -c 5000000 /dev/zero > numbers.bin
curl -T numbers.bin localhost:8080/upload
#> Received
```

Call `stream$next_chunk()` to get a promise of the next chunk, or of `NULL` after the last one.
To show the progress in a browser, publish it on an [event channel](#event-channels).

If the client leaves during an upload, `next_chunk()` is an error and the file is incomplete.
Delete it, or write to a temporary file first.

Use a layer to check a token or the `Content-Length` header before the body is read.

In a form upload, the file and the other fields are in one body, and you have to separate them yourself.
To send only the file, use JavaScript:

```js
fetch("/upload", { method: "PUT", body: input.files[0] });
```
