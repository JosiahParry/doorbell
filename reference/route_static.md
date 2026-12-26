# Serve a directory of files

'Rust' reads and sends the files, so doorbell serves them while R is
busy. If no file matches, doorbell tries the other routes.

## Usage

``` r
route_static(router, path, dir, ...)
```

## Arguments

- router:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- path:

  String. The path where the files start, such as `"/assets"`.

- dir:

  String. The directory.

- ...:

  Options for
  [`staticPath()`](https://josiahparry.github.io/doorbell/reference/staticPath.md),
  such as `headers`.

## Value

The router, with the directory added.

## Details

doorbell serves every file in `dir`, including hidden files such as
`.Renviron` and the targets of symbolic links. Use a directory that
contains only public files.

Browsers can show an old copy of a file for a while. To make them ask
each time whether it changed, use
`headers = list("Cache-Control" = "no-cache")`.

## Examples

``` r
site <- system.file("example-static-site", package = "doorbell")
router() |> route_static("/", site)
#> <router>
#>   FILES  /  # /home/runner/work/_temp/Library/doorbell/example-static-site
```
