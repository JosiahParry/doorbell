# Broadcast event streams

A channel that any number of clients subscribe to. Route to it with
[`route()`](https://josiahparry.github.io/doorbell/reference/router.md):
subscribing happens in Rust and never involves R. Calling
`channel$publish(data, event = NULL, id = NULL)` formats the event once
and Rust sends it to every subscriber, so publishing costs the same for
one client or ten thousand. `channel$subscribers()` counts connected
clients.

## Usage

``` r
sse_channel(capacity = 256L)
```

## Arguments

- capacity:

  How many events a slow client may fall behind.

## Details

A client that falls more than `capacity` events behind skips ahead and
is sent a comment saying how many it missed.

## Examples

``` r
news <- sse_channel()
app <- router() |> route("GET", "/news", news)
# later, from anywhere in the session:
news$publish("{\"headline\": \"hello\"}", event = "news")
#> [1] 0
```
