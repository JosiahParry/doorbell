# stream.R

Two streams: a large export in chunks, and a clock with server-sent events.

```r
# Two streams: a large export in chunks, and a clock with server-sent events.
#
#   Rscript -e 'source(system.file("examples/stream.R", package = "doorbell"))'
#
#   curl -N localhost:8080/rows
#   curl -N localhost:8080/clock

library(doorbell)

# send_chunks() calls the function for more rows whenever the client is ready for
# them, so a slow client doesn't fill the memory.
export_rows <- function() {
  stream_response(content_type = "application/x-ndjson", function(stream) {
    row <- 0L
    stream$send_chunks(function() {
      if (row < 100000L) {
        row <<- row + 1000L
        sprintf("{\"row\":%d}\n", row - 999:0)
      }
    })
  })
}

# The loop ends when the client leaves, because send() fails.
show_clock <- function() {
  stream_events(coro::async(function(stream) {
    repeat {
      await(stream$send(format(Sys.time()), event = "tick"))
      await(coro::async_sleep(1))
    }
  }))
}

app <- router() |>
  route_get("/rows", export_rows) |>
  route_get("/clock", show_clock)

serve(app, port = 8080)
```

