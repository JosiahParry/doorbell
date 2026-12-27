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

Prefer events over WebSockets if only the server sends.
A browser reconnects by itself, and the client can still send with ordinary requests.

## Event channels

Pass the channel to a route instead of a function.
`publish()` sends an event to every client.
R does that work once, even for ten thousand clients, and Rust sends the copies.

You can publish from anywhere in the app: a handler, a timer, or the console.

```r
publish_time <- function() {
  orders$publish(format(Sys.time()), event = "time")
  later::later(publish_time, 1)
}
publish_time()
```

If a client is more than 256 events behind, doorbell skips the oldest ones for it.
Change that number with `event_channel(capacity = 1000)`.

Old events aren't stored.
Clients get only what you publish after they connect, so load the current values with an ordinary request first.

## Events for one client

Pass an async function to `stream_events()`, and send events to one client with its argument `stream`:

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

The sleep stands in for your own work.
Never call `Sys.sleep()` in a stream, because R can't do anything else in that time.

The response ends when the function is done.
If the client leaves first, `await(stream$send())` fails and the function stops.
Use `on.exit()` in it to close files or connections.

## Large responses

Use `stream_response()` to send a response in parts, so that you never have all of it in memory.
Give `stream$send_chunks()` a function that returns the next part, and `NULL` after the last one:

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

Raw vectors and text are sent as they are, and any other object as a line of JSON.

R can often produce data faster than a client can download it.
If 2 MB wait for the client, `send_chunks()` pauses until there is room, and R handles other requests.
It stops if the client leaves.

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

If the file doesn't change, use [`route_static()`](static-files.md) instead, because it never calls R.

## Results as they are ready

If each part of the response comes from slow work, write an async function and send each part with `await(stream$send())`.
Here, another R process fits three models, and the client gets each result as soon as it is ready:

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

Each `await()` pauses the function, and R handles other requests until it continues:

- `await(mirai())` waits for the result.
- `await(stream$send())` continues at once, unless 2 MB wait for a slow client.

The response ends when the function is done, so you don't have to call `stream$close()`.
If the client leaves, `await(stream$send())` fails and the function stops.
Put your clean-up in `on.exit()`, which runs in both cases.

Always write `await()` in front of `stream$send()`.
Without it, the function doesn't pause for a slow client, and all the data waits in memory.

| The next part | Use |
| --- | --- |
| is there when you ask for it, as in a file or a query | `stream$send_chunks()` |
| needs a promise, as from `mirai()`, httr2 or a language model | `await(stream$send())` |

For files and rows, `send_chunks()` is much faster, because R needs about 0.2 ms for each `await()`.

## Large uploads

By default, doorbell reads the whole body before it calls the handler, and an upload of 1 GB needs more than 1 GB of memory.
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

`stream$next_chunk()` returns a promise, and its value is `NULL` after the last chunk.
R can send other responses while it waits for a chunk.
To show the progress in a browser, publish it on an [event channel](#event-channels) instead of printing it.

If the client leaves in the middle of an upload, `next_chunk()` fails and the handler stops with an error.
The file then has only the first part of the upload, so delete it or write to a temporary file first.

Layers run before the body arrives.
Check a token or the `Content-Length` header there to reject an upload early.

In a form upload, the file and the other fields are in one body, and you would have to separate them yourself.
To send only the file, use JavaScript:

```js
fetch("/upload", { method: "PUT", body: input.files[0] });
```
