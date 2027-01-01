# Broadcast events to many clients

Use an event channel as a [`route()`](route.md) handler. Publish an event once to send it to
every client, at the same cost in R for one client or ten thousand.

## Usage

``` r
event_channel(capacity = 256L)
```

## Arguments

|  |  |
|----|----|
| `capacity` | Integer. How many events a slow client may fall behind.
Clients that are further behind miss the oldest events, and get the number of
missed events in a comment. |

## Details

- `channel$publish(data, event = NULL, id = NULL)`: send an event to every client.
  The value is the number of clients. `data` is converted as in
  [`stream_events()`](stream_events.md).

- `channel$subscribers()`: count the clients.

## Value

An event channel.

## Examples

``` r
news <- event_channel()
app <- router() |> route_get("/news", news)
news$publish("The kettle is on", event = "headline")
```
