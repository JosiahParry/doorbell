# Run a package that uses 'httpuv' on doorbell

`mask_httpuv()` replaces the 'httpuv' functions that `pkg` imports with
doorbell's versions, so its servers run on doorbell. `unmask_httpuv()`
puts the originals back. Neither affects a server that you already
started.

## Usage

``` r
mask_httpuv(pkg)

unmask_httpuv(pkg)
```

## Arguments

- pkg:

  String. A package that imports from 'httpuv'.

## Value

The names of the replaced functions, invisibly.

## Details

This changes the namespace of a loaded package for the rest of the
session. `mask_httpuv("httpuv")` changes 'httpuv' itself, which also
redirects
[`httpuv::startServer()`](https://rstudio.github.io/httpuv/reference/startServer.html)
calls in every package.

## See also

[`mask_shiny()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
and the other wrappers for tested frameworks.

## Examples

``` r
print(mask_httpuv("fiery"))
#> [1] "service"               "startDaemonizedServer" "startServer"          
#> [4] "stopDaemonizedServer"  "stopServer"           
unmask_httpuv("fiery")
```
