# Run a package that imports httpuv on doorbell

`mask_httpuv()` rebinds the httpuv functions that `pkg` imports (such as
[`startServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md)
and
[`service()`](https://josiahparry.github.io/doorbell/reference/service.md))
to their doorbell equivalents, so the package's servers run on doorbell
without code changes. `unmask_httpuv()` restores the originals. Servers
already running are not affected.

## Usage

``` r
mask_httpuv(pkg)

unmask_httpuv(pkg)
```

## Arguments

- pkg:

  Name of a loaded package that imports from httpuv.

## Value

The names of the rebound functions, invisibly.

## Details

This is experimental and meant for trying doorbell with existing
frameworks; it changes another package's namespace at runtime. It covers
functions `pkg` imports. `mask_httpuv("httpuv")` instead rebinds inside
httpuv itself, which also redirects `httpuv::fn()` calls, for every
package in the session.

## Examples

``` r
if (FALSE) { # \dontrun{
mask_httpuv("fiery")
app <- fiery::Fire$new()
app$ignite() # now served by doorbell
unmask_httpuv("fiery")
} # }
```
