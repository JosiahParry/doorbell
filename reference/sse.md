# Server-sent events

Return `sse(setup)` from a handler to answer with an event stream.
`setup(stream)` runs once the response headers are sent, and sends
events with `stream$send(data, event = NULL, id = NULL, retry = NULL)`
whenever it likes. Sending never blocks: schedule work with
[`later::later()`](https://later.r-lib.org/reference/later.html),
promises, or
[`coro::async()`](https://coro.r-lib.org/reference/async.html)
functions, which all run on R's event loop.

## Usage

``` r
sse(setup)
```

## Arguments

- setup:

  A function of one argument, the stream.

## Value

An object to return from a handler.

## Details

The stream stays open until `stream$close()` is called, the client
disconnects, or, if `setup` returns a promise (as
[`coro::async()`](https://coro.r-lib.org/reference/async.html) functions
do), that promise settles. Functions registered with `stream$on_close()`
run in every case. Rust sends keep-alive comments while the stream is
idle.

A reconnecting client sends the id of the last event it saw, available
as `req$header("last-event-id")`.

## See also

[`sse_channel()`](https://josiahparry.github.io/doorbell/reference/sse_channel.md)
to send the same events to many clients.

## Examples

``` r
app <- router() |>
  route("GET", "/ticks", function(req) {
    sse(function(stream) {
      n <- 0
      tick <- function() {
        if (!stream$is_open()) return()
        n <<- n + 1
        stream$send(n, event = "tick", id = n)
        later::later(tick, 1)
      }
      tick()
    })
  })
```
