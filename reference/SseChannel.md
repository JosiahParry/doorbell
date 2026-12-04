# An event stream many clients subscribe to. Publishing formats the event once; Rust copies it to every subscriber.

An event stream many clients subscribe to. Publishing formats the event
once; Rust copies it to every subscriber.

## Usage

``` r
SseChannel
```

## Methods

### Method `new`

`capacity` is how many events a slow client may fall behind before it
skips ahead.

### Method `publish`

Send an event to every subscriber. Returns how many are subscribed.
