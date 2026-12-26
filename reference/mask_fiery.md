# Run a web framework on doorbell

Call one of these before you start an app, and doorbell serves the app
instead of 'httpuv'. You don't have to change the app.

## Usage

``` r
mask_fiery()

mask_plumber2()

mask_shiny(cache_page = NULL)

mask_ambiorix()
```

## Arguments

- cache_page:

  Number. Seconds to cache the page 'shiny' builds from `ui`, or `NULL`.
  Leave it `NULL` if `ui` is a function that reads the request.

## Value

The names of the replaced functions, invisibly.

## Details

`mask_plumber2()` also covers 'fiery', which 'plumber2' runs on.
`mask_ambiorix()` changes 'httpuv' for every package in the session.

## Differences from 'httpuv'

- doorbell rejects malformed requests that 'httpuv' accepts, such as a
  raw backslash in the path.

- Static files support range requests.

- The Rook environment has one more field, `doorbell.request`.

## See also

[`api_cache()`](https://josiahparry.github.io/doorbell/reference/api_cache.md)
and
[`send_stream()`](https://josiahparry.github.io/doorbell/reference/send_stream.md)
for 'plumber2' apps on doorbell.

## Examples

``` r
mask_shiny()

app <- shiny::shinyApp(
  ui = shiny::fluidPage("Hello from doorbell"),
  server = function(input, output) NULL
)
if (interactive()) {
  shiny::runApp(app)
}

unmask_httpuv("shiny")
```
