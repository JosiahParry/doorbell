# A running server. Dropping it does not stop it; call `stop()`.

A running server. Dropping it does not stop it; call
[`stop()`](https://rdrr.io/r/base/stop.html).

## Usage

``` r
HttpServer
```

## Methods

### Method `start_tcp`

Bind a TCP listener and start serving.

### Method `start_pipe`

Bind a Unix domain socket and start serving.

### Method `port`

The bound port (useful when started on port 0).

### Method `stop`

Stop accepting, close every connection, and wait until the listening
socket is released.
