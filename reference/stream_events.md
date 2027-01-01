# Stream server-sent events

Use `stream_events()` to send events to one client. Read them in a browser with
`⁠new EventSource(url)⁠`.

## Usage

``` r
stream_events(setup)
```

## Arguments

|         |                         |
|---------|-------------------------|
| `setup` | Function of the stream. |

## Details

- `stream$send(data, event = NULL, id = NULL, retry = NULL)`: send an event.
  Text is sent as it is, tags as HTML, and other objects as JSON, as in
  [`as_response()`](as_response.md).

- `stream$comment(text)`: send a line that clients ignore.

- `stream$close()` and `stream$on_close(callback)`: see [`stream_response()`](stream_response.md).

Write `setup` with `coro::async()` and call `await(stream$send(data))`, as in
[`stream_response()`](stream_response.md). It is stopped when the client leaves.

A comment is sent after every 15 seconds without an event, so that proxies don't
close the connection. After a browser reconnects, read the last `id` it got from
`req$header("last-event-id")`.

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
