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

# Write the next chunk after the client takes the last one, so a slow client
# doesn't fill R's memory.
export_rows <- function() {
  stream_response(content_type = "application/x-ndjson", function(stream) {
    row <- 0L
    write_chunk <- function() {
      if (!stream$is_open()) {
        return()
      }
      if (stream$buffered() < 1e6) {
        stream$write(sprintf("{\"row\":%d}\n", row + 1:1000))
        row <<- row + 1000L
      }
      if (row < 1e5) later::later(write_chunk) else stream$close()
    }
    write_chunk()
  })
}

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

app <- router() |>
  route_get("/rows", export_rows) |>
  route_get("/clock", show_clock)

serve(app, port = 8080)
```

