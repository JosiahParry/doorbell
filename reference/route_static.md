# Serve a directory of files

Files are served without R, so people can load them while R is busy. If there is no
file for a path, your other routes are used.

## Usage

``` r
route_static(router, path, dir, ..., max_age = 86400)
```

## Arguments

|  |  |
|----|----|
| `router` | A [`router()`](router.md). |
| `path` | String. The path where the files start, such as `"/assets"`. |
| `dir` | String. The directory. |
| `...` | Options for [`staticPath()`](staticPath.md), such as `headers`. |
| `max_age` | Number. How long browsers can keep a file, in seconds. Use `NULL`
to let the browser choose. A `Cache-Control` in `headers` is used instead. |

## Details

Every file in `dir` is public, including hidden files such as `.Renviron` and the
targets of symbolic links. Use a directory that contains only public files.

By default, browsers keep a file for a day, so people can get an old copy after
you change it. To check for a new version each time, use `max_age = 0`.

## Value

The router, with the directory added.

## Examples

``` r
site <- system.file("example-static-site", package = "doorbell")
router() |> route_static("/", site)

# Keep files for an hour
router() |> route_static("/", site, max_age = 3600)
```
