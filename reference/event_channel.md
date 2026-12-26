# Broadcast events to many clients

Use an event channel as a [`route()`](route.md) handler. 'Rust' subscribes each client
and delivers each event, so publishing costs R the same for one client or
ten thousand.

## Usage

``` r
event_channel(capacity = 256L)
```

## Arguments

|  |  |
|----|----|
| `capacity` | Integer. How many events a slow client may fall behind.
If it is further behind, doorbell skips the oldest and sends the number of
missed events in a comment. |

## Details

- `channel$publish(data, event = NULL, id = NULL)` sends an event to every
  client and returns how many there are. It converts `data` as
  [`stream_events()`](stream_events.md) does.

- `channel$subscribers()` counts the clients.

## Value

An event channel.

## Examples

``` r
news <- event_channel()
app <- router() |> route_get("/news", news)
news$publish("The kettle is on", event = "headline")
```
