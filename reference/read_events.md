# Read server-sent events

`read_events()` subscribes to an event stream and calls `on_event` for each
event. It returns at once, and R stays free for other work.

## Usage

``` r
read_events(source, on_event, headers = list(), around = NULL)
```

## Arguments

|  |  |
|----|----|
| `source` | String or [`event_channel()`](event_channel.md). The URL of an event stream, which can
be in the same R process. An event channel needs no URL and no server. |
| `on_event` | Function. Receives each event. |
| `headers` | Named list. Request headers for a URL, such as an API key. Use
`Last-Event-ID` to continue where you stopped. |
| `around` | Function, for packages that build on doorbell. doorbell calls
`around(run)` when events arrive, and `run()` calls `on_event` for each of
them. Use it to do something once for many events, such as drawing a page. |

## Details

`on_event` receives a list:

- `type`: the event's name, or `"message"` if it has none.

- `data`: an R object if the server sent a JSON array or object, and
  otherwise text.

- `id`: the event's id, or `NULL`.

Events arrive in order, one at a time. If `on_event` returns a promise, as a
`coro::async()` function does, the next event waits for it. After an error,
doorbell prints a message and continues with the next event.

If the connection ends, doorbell connects again after 1 second, or after the
`retry` time from the server. It sends the last `id` in the `Last-Event-ID`
header, so that the server can send what you missed. If doorbell can't connect,
it waits longer after each attempt, up to 10 seconds. After a status such as
204, 401 or 404, it prints a message and stops.

While R is busy, up to 2 MB of events wait in memory, and the rest wait on the
server. Events from an [`event_channel()`](event_channel.md) have no limit.

## Value

A list with a function, `close()`, which ends the subscription.

## See Also

[`stream_events()`](stream_events.md) and [`event_channel()`](event_channel.md) to send events.

## Examples

``` r
news <- event_channel()
reader <- read_events(news, \(event) print(event$data))
news$publish(list(headline = "The kettle is on"))
# R does this by itself when the console is idle.
service(100)
reader$close()

read_events(
  "https://api.example.com/orders",
  \(event) cat(event$type, event$data$item, "\n"),
  headers = list(Authorization = paste("Bearer", Sys.getenv("API_KEY")))
)
```
