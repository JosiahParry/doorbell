# Describe a directory of files to serve

Use these in the `staticPaths` element of an [`startServer()`](startServer.md) app. For a
router, use [`route_static()`](route_static.md).

## Usage

``` r
staticPath(
  path,
  indexhtml = NULL,
  fallthrough = NULL,
  html_charset = NULL,
  headers = NULL,
  validation = NULL
)

excludeStaticPath()
```

## Arguments

|                |                                                          |
|----------------|----------------------------------------------------------|
| `path`         | String. The directory.                                   |
| `indexhtml`    | Bool. Serve `index.html` for a directory?                |
| `fallthrough`  | Bool. Send a request to R if there is no such file? If   
                  `FALSE`, the client gets a 404 response.                  |
| `html_charset` | String. Character set of HTML files, or `""` to leave it 
                  out.                                                      |
| `headers`      | Named list or character vector. Extra response headers.  |
| `validation`   | String. A header each request must have, written as      
                  `'"name" == "value"'`. Others get a 403 response.         |

## Details

'Rust' serves the files, so they load while R is busy.
`excludeStaticPath()` sends a path inside a served directory to R instead.

If an option is `NULL`, doorbell uses the value in [`staticPathOptions()`](staticPathOptions.md).

## Value

A `staticPath` object.

## Examples

``` r
site <- system.file("example-static-site", package = "doorbell")
app <- list(staticPaths = list(
  "/" = staticPath(site, headers = list("Cache-Control" = "max-age=3600")),
  "/api" = excludeStaticPath()
))
server <- startServer("127.0.0.1", 0, app)
server$stop()
```
