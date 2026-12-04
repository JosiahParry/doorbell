# Options for static paths

Options for static paths

## Usage

``` r
staticPathOptions(
  indexhtml = TRUE,
  fallthrough = FALSE,
  html_charset = "utf-8",
  headers = list(),
  validation = character(0),
  exclude = FALSE
)
```

## Arguments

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

- exclude:

  Internal; see
  [`excludeStaticPath()`](https://josiahparry.github.io/doorbell/reference/staticPath.md).
