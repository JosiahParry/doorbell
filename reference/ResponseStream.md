# One client's streamed response, as seen from R.

One client's streamed response, as seen from R.

## Usage

``` r
ResponseStream
```

## Methods

### Method `write`

Send a chunk: a raw vector, or a character vector written as UTF-8 text
with nothing between elements. Returns `FALSE` if the stream is closed.

### Method `buffered`

Bytes written but not yet taken by the connection.

### Method `close`

End the response once everything written has been sent.

### Method `on_close`

Register a function to run when the stream closes, for whatever reason.
