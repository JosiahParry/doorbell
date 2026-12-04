# Serve a router

Serve a router

## Usage

``` r
serve(router, host = "127.0.0.1", port = 8080L, block = !interactive())
```

## Arguments

- router:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- host, port:

  Address to listen on. Port `0` picks a free port.

- block:

  Keep serving until interrupted? If `FALSE`, return the server, which
  then serves whenever R is idle or
  [`service()`](https://josiahparry.github.io/doorbell/reference/service.md)
  runs.

## Value

A server object, invisibly when `block` is `FALSE`.
