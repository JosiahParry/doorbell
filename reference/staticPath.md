# Serve files from a directory

Static paths are served entirely by Rust worker threads, so they keep
working while R is busy. `staticPath()` maps a URL prefix to a local
directory. `excludeStaticPath()` carves a prefix out of a static path so
that requests reach the app's `call` function instead.

## Usage

``` r
staticPath(
  path,
  indexhtml = NULL,
  fallthrough = NULL,
  html_charset = NULL,
  headers = NULL,
  validation = NULL
)

excludeStaticPath()
```

## Arguments

- path:

  The local directory.

- indexhtml:

  Serve `index.html` for requests to a directory?

- fallthrough:

  If a file doesn't exist, pass the request to the app (`TRUE`) instead
  of answering 404 from Rust (`FALSE`)?

- html_charset:

  Charset added to the `Content-Type` of HTML files; `""` adds none.

- headers:

  Extra response headers, as a named list or character vector.

- validation:

  Optional header check of the form `'"name" == "value"'`. Requests
  without a matching header get 403.

## Details

Any option left `NULL` is inherited from the server's
[`staticPathOptions()`](https://josiahparry.github.io/doorbell/reference/staticPathOptions.md).
