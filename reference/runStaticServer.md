# Serve a directory

Serve a directory

## Usage

``` r
runStaticServer(
  dir = getwd(),
  host = "127.0.0.1",
  port = NULL,
  ...,
  background = FALSE,
  browse = interactive()
)
```

## Arguments

- dir:

  Directory to serve.

- host, port:

  Address; by default port 7446 or a random free port.

- ...:

  Passed to
  [`staticPath()`](https://josiahparry.github.io/doorbell/reference/staticPath.md).

- background:

  Return immediately instead of blocking?

- browse:

  Open a browser?
