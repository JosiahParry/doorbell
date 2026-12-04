# One client's event stream, as seen from R.

One client's event stream, as seen from R.

## Usage

``` r
SseStream
```

## Methods

### Method `send`

Send an event. `data` may contain newlines; it is split into `data:`
lines. Returns `FALSE` if the stream is closed.

### Method `comment`

Send a comment, which clients ignore.

### Method `close`

End the response.

### Method `on_close`

Register a function to run when the stream closes, for whatever reason.
