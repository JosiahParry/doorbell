# Run a package that uses 'httpuv' on doorbell

`mask_httpuv()` replaces the 'httpuv' functions that `pkg` imports with
doorbell's versions, so its servers run on doorbell. `unmask_httpuv()` puts
the originals back. Neither affects a server that you already started.

## Usage

``` r
mask_httpuv(pkg)

unmask_httpuv(pkg)
```

## Arguments

|       |                                               |
|-------|-----------------------------------------------|
| `pkg` | String. A package that imports from 'httpuv'. |

## Details

This changes the namespace of a loaded package for the rest of the session.
`mask_httpuv("httpuv")` changes 'httpuv' itself, which also redirects
`httpuv::startServer()` calls in every package.

## Value

The names of the replaced functions, invisibly.

## See Also

[`mask_shiny()`](mask_fiery.md) and the other wrappers for tested frameworks.

## Examples

``` r
print(mask_httpuv("fiery"))
unmask_httpuv("fiery")
```
