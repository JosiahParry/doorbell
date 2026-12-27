# Stream server-sent events

`stream_events()` sends events to one client. A browser reads them with
`⁠new EventSource(url)⁠`.

## Usage

``` r
stream_events(setup)
```

## Arguments

|         |                                |
|---------|--------------------------------|
| `setup` | Function. Receives the stream. |

## Details

- `stream$send(data, event = NULL, id = NULL, retry = NULL)` sends an event.
  Text is sent as it is, tags as HTML, and other objects as JSON, as in
  [`as_response()`](as_response.md).

- `stream$comment(text)` sends a line that clients ignore.

- `stream$close()` and `stream$on_close(callback)` do the same as in
  [`stream_response()`](stream_response.md).

Write `setup` with `coro::async()` and call `await(stream$send(data))`, as in
[`stream_response()`](stream_response.md). It stops when the client leaves.

doorbell sends a comment every 15 seconds without an event, so that proxies
don't close the connection. When a browser reconnects, the last `id` it got is
in `req$header("last-event-id")`.

## Value

A stream, for a [`route()`](route.md) handler to return.

## See Also

[`event_channel()`](event_channel.md) to send the same events to many clients.

## Examples

``` r
send_time <- coro::async(function(stream) {
  repeat {
    await(stream$send(format(Sys.time()), event = "tick"))
    await(coro::async_sleep(1))
  }
})

router() |>
  route_get("/clock", \() stream_events(send_time))
```
