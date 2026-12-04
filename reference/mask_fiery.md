# Run a web framework on doorbell

Convenience wrappers around
[`mask_httpuv()`](https://josiahparry.github.io/doorbell/reference/mask_httpuv.md)
for the frameworks doorbell has been tested with. Call one before
starting the app. plumber2 runs on fiery, so `mask_plumber2()` masks
fiery. ambiorix calls `httpuv::fn()` directly, so `mask_ambiorix()`
masks httpuv itself, for every package in the session.

## Usage

``` r
mask_fiery()

mask_plumber2()

mask_shiny(cache_page = NULL)

mask_ambiorix()
```

## Arguments

- cache_page:

  Seconds to cache Shiny's rendered UI page in Rust, or `NULL` (the
  default) for no caching. Only use it when `ui` doesn't depend on the
  request (a `ui` written as `function(req)` usually does). Applies to
  apps started after the call.

## Value

The names of the rebound functions, invisibly.

## Examples

``` r
if (FALSE) { # \dontrun{
doorbell::mask_shiny()
shiny::runApp("my-app")
} # }
```
