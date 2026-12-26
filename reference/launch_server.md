# Start the app that a `_server.yml` file describes

Hosting platforms that support `_server.yml` call `launch_server()` for
you.

## Usage

``` r
launch_server(settings, host = NULL, port = NULL, ...)
```

## Arguments

- settings:

  String. The path to `_server.yml`.

- host, port:

  The address and port to listen on. They replace the ones in
  `_server.yml`, unless they are `NULL`.

- ...:

  Ignored.

## Value

`NULL`, invisibly, after the server stops.

## Details

    engine: doorbell
    constructor: app.R
    options:
      host: 0.0.0.0
      port: 8000

`constructor` is an R file next to `_server.yml` that ends with a
[`router()`](https://josiahparry.github.io/doorbell/reference/router.md)
or a call to
[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md).
Its paths start from that folder. `options` are optional, and replace
the arguments of
[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md).
