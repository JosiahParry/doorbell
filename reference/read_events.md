# Read server-sent events

Use `read_events()` to subscribe to an event stream, and call `on_event` for each
event. R isn't blocked.

## Usage

``` r
read_events(source, on_event, headers = list(), around = NULL)
```

## Arguments

|  |  |
|----|----|
| `source` | String or [`event_channel()`](event_channel.md). The URL of an event stream, which can
be in the same R process. An event channel needs no URL and no server. |
| `on_event` | Function of an event. |
| `headers` | Named list. Request headers for a URL, such as an API key. Use
`Last-Event-ID` to continue where you stopped. |
| `around` | Function of `run`, for packages that build on doorbell. It is called
when there are new events. Call `run()` in it to call `on_event` for each of
them. Use it to do something once for many events, such as drawing a page. |

## Details

The argument of `on_event` is a list:

- `type`: the event's name, or `"message"` if it has none.

- `data`: an R object for a JSON array or object, and otherwise text.

- `id`: the event's id, or `NULL`.

You get events in order, one at a time. Return a promise from `on_event`, as from
a `coro::async()` function, to get the next event after it is done. An error is
printed as a message, and you still get the next event.

After a lost connection, doorbell connects again in 1 second, or in the `retry`
time from the server. The last `id` is sent in the `Last-Event-ID` header, so that
you can get the events you missed. The wait between failed attempts is longer each
time, up to 10 seconds. After a status such as 204, 401 or 404, you get a message
and the subscription is over.

While R is busy, up to 2 MB of events are kept in memory, and the rest on the
server. There is no limit for events from an [`event_channel()`](event_channel.md).

## Value

A list with a function, `close()`, to end the subscription.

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
