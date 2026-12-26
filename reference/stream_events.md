# Stream server-sent events

`stream_events()` sends events to one client. A browser reads them with
`new EventSource(url)`.

## Usage

``` r
stream_events(setup)
```

## Arguments

- setup:

  Function. Receives the stream.

## Value

A stream, for a
[`route()`](https://josiahparry.github.io/doorbell/reference/route.md)
handler to return.

## Details

- `stream$send(data, event = NULL, id = NULL, retry = NULL)` queues an
  event and returns at once. It returns `FALSE` after the client leaves.
  Text stays text, tags become HTML, and other objects become JSON, as
  in
  [`as_response()`](https://josiahparry.github.io/doorbell/reference/as_response.md).

- `stream$comment(text)` sends a line that clients ignore.

- `stream$buffered()`, `stream$is_open()`, `stream$on_close(callback)`
  and `stream$close()` do the same as in
  [`stream_response()`](https://josiahparry.github.io/doorbell/reference/stream_response.md).

doorbell sends a comment every 15 seconds without an event, so proxies
keep the connection. A browser that reconnects sends the last `id` it
saw as `req$header("last-event-id")`.

## See also

[`event_channel()`](https://josiahparry.github.io/doorbell/reference/event_channel.md)
to send the same events to many clients.

## Examples

``` r
router() |>
  route_get("/clock", \() {
    stream_events(function(stream) {
      tick <- function() {
        if (stream$is_open()) {
          stream$send(format(Sys.time()), event = "tick")
          later::later(tick, 1)
        }
      }
      tick()
    })
  })
#> <router>
#>   GET    /clock
```
