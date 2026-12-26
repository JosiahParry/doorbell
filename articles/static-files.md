# Static files

``` r

library(doorbell)

dir.create("www", showWarnings = FALSE)
writeLines("<h1>Hello</h1>", "www/index.html")
writeLines("h1 { color: tomato; }", "www/style.css")

app <- router() |>
  route_static("/", "www") |>
  route_get("/api/cars", \() head(mtcars, 1))

serve(app, port = 8080)
```

``` sh
curl localhost:8080/
#> <h1>Hello</h1>
curl localhost:8080/style.css
#> h1 { color: tomato; }
```

Rust reads and sends the files, so they arrive quickly even while R is
busy. `/` sends `index.html`, and a path that matches no file goes to
your routes.

doorbell serves every file in the folder, also ones such as `.Renviron`.
Keep public files in a folder of their own, and never serve the folder
of your app.

## Tell browsers how long to keep files

By default, doorbell doesn’t say how long to keep a file, so each
browser decides, and can show an old one for a while. Set a header to
choose the time:

``` r

router() |>
  route_static(
    "/assets",
    "www",
    headers = list("Cache-Control" = "public, max-age=86400")
  ) |>
  serve(port = 8080)
```

``` sh
curl -sI localhost:8080/assets/style.css | grep -i cache-control
#> cache-control: public, max-age=86400
```

Use a long time only for files that get a new name when they change.
With `no-cache`, browsers ask each time whether the file changed.

## Files that need a check

[`route_static()`](https://josiahparry.github.io/doorbell/reference/route_static.md)
has no layers, so everybody can read those files. For private files, use
a route with
[`response_file()`](https://josiahparry.github.io/doorbell/reference/response.md).
Look the file up in a list, and never paste a path from the request into
a file name, because `../` leads out of the folder.

``` r

reports <- c(march = "reports/march.pdf", april = "reports/april.pdf")

send_report <- function(req) {
  name <- req$params$name
  if (!name %in% names(reports)) {
    abort_request(404L)
  }
  response_file(reports[[name]], download = paste0(name, ".pdf"))
}

router() |>
  route_get("/reports/{name}", send_report, layers = list(signed_in_only))
```

`signed_in_only()` is the layer from [Sessions and
sign-in](https://josiahparry.github.io/doorbell/articles/sessions.md).

## Apps with a router in the browser

A React app often needs `index.html` for every path. Send it for paths
that match nothing else:

``` r

router() |>
  route_static("/", "www") |>
  route_fallback(\(req) response_file("www/index.html")) |>
  serve(port = 8080)
```

``` sh
curl localhost:8080/settings/profile
#> <h1>Hello</h1>
```

## Serve one folder

To look at a folder of files without an app, call
`runStaticServer("www")`.
