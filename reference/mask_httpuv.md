# Run a package that uses 'httpuv' on doorbell

Use `mask_httpuv()` to replace the 'httpuv' functions that `pkg` imports, and
run its servers on doorbell. Use `unmask_httpuv()` to put the originals back.
Servers that you already started aren't affected.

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

The namespace of the package is changed for the rest of the session. Use
`mask_httpuv("httpuv")` to change 'httpuv' itself, and with it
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
