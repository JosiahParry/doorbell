# Serve a directory of files

Files are served without R, so people can load them while R is busy. If there is no
file for a path, your other routes are used.

## Usage

``` r
route_static(router, path, dir, ...)
```

## Arguments

|  |  |
|----|----|
| `router` | A [`router()`](router.md). |
| `path` | String. The path where the files start, such as `"/assets"`. |
| `dir` | String. The directory. |
| `...` | Options for [`staticPath()`](staticPath.md), such as `headers`. |

## Details

Every file in `dir` is public, including hidden files such as `.Renviron` and the
targets of symbolic links. Use a directory that contains only public files.

By default, people can get an old copy of a file for a while. To check for a new
version each time, use `headers = list("Cache-Control" = "no-cache")`.

## Value

The router, with the directory added.

## Examples

``` r
site <- system.file("example-static-site", package = "doorbell")
router() |> route_static("/", site)
```
