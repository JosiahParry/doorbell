# Run a web framework on doorbell

Call one of these before you start an app, to serve it with doorbell instead of
'httpuv'. You don't have to change the app.

## Usage

``` r
mask_fiery()

mask_plumber2()

mask_shiny(cache_page = NULL)

mask_ambiorix()
```

## Arguments

|  |  |
|----|----|
| `cache_page` | Number. Seconds to cache the page from `ui`, or `NULL`. Leave
it `NULL` if `ui` is a function and you read the request in it. |

## Details

`mask_plumber2()` is also for 'fiery', which 'plumber2' runs on. With
`mask_ambiorix()`, 'httpuv' is changed for every package in the session.

## Value

The names of the replaced functions, invisibly.

## Differences from 'httpuv'

- Malformed requests that 'httpuv' accepts are rejected, such as a raw backslash
  in the path.

- Range requests work for static files.

- There is one more field in the Rook environment, `doorbell.request`.

## See Also

[`api_cache()`](api_cache.md) and [`send_stream()`](send_stream.md) for 'plumber2' apps on doorbell.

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
