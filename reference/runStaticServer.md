# Serve a directory of files

Serve a directory of files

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

  String. The directory.

- host:

  String. Address to listen on.

- port:

  Integer. Port to listen on. By default 7446, or a random port if that
  is taken.

- ...:

  Options for
  [`staticPath()`](https://josiahparry.github.io/doorbell/reference/staticPath.md).

- background:

  Bool. Return at once and serve files in the background?

- browse:

  Bool. Open a browser?

## Value

The server, invisibly, if `background` is `TRUE`.

## Examples

``` r
site <- system.file("example-static-site", package = "doorbell")
server <- runStaticServer(site, background = TRUE, browse = FALSE)
#> Serving: '/home/runner/work/_temp/Library/doorbell/example-static-site'
#> View at: http://127.0.0.1:7446
server$stop()
```
