# Run a server until interrupted

Run a server until interrupted

## Usage

``` r
runServer(host, port, app, interruptIntervalMs = NULL)
```

## Arguments

- host:

  Address to listen on, e.g. `"127.0.0.1"` or `"0.0.0.0"`.

- port:

  Port to listen on; `0` picks a free port (see `$getPort()`).

- app:

  The application.

- interruptIntervalMs:

  Ignored; kept for compatibility.
