# Process requests

Handle pending HTTP requests, WebSocket messages, and
[`later::later()`](https://later.r-lib.org/reference/later.html)
callbacks. When the R console is idle this happens on its own; call
`service()` when R is busy running code.

## Usage

``` r
service(timeoutMs = ifelse(interactive(), 100, 1000))
```

## Arguments

- timeoutMs:

  Approximate number of milliseconds to wait before returning. If 0 or
  `Inf`, keep processing until
  [`interrupt()`](https://josiahparry.github.io/doorbell/reference/interrupt.md)
  is called. If `NA`, process whatever is pending without waiting.

## Value

`TRUE`, invisibly.

## Details

Unlike httpuv, `service()` waits on doorbell's event channel directly,
so while it runs requests are handed to R without going through the
later event loop.
