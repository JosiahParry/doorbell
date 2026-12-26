# Set default options for static paths

Set default options for static paths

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

|  |  |
|----|----|
| `indexhtml` | Bool. Serve `index.html` for a directory? |
| `fallthrough` | Bool. Send a request to R if there is no such file? If
`FALSE`, doorbell sends a 404 response. |
| `html_charset` | String. Character set of HTML files, or `""` to leave it
out. |
| `headers` | Named list or character vector. Extra response headers. |
| `validation` | String. A header to require in each request, written as
`'"name" == "value"'`. doorbell rejects other requests with a 403 response. |
| `exclude` | Bool. Send every request to R? See [`excludeStaticPath()`](staticPath.md). |

## Value

A `staticPathOptions` object.

## Examples

``` r
staticPathOptions(fallthrough = TRUE)
```
