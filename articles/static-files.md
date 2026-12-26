# Static files

Serve a website, images, and downloads without using R.

```r
library(doorbell)

dir.create("www", showWarnings = FALSE)
writeLines("<h1>Hello</h1>", "www/index.html")
writeLines("h1 { color: tomato; }", "www/style.css")

app <- router() |>
  route_static("/", "www") |>
  route_get("/api/cars", \() head(mtcars, 1))

serve(app, port = 8080)
```

```sh
curl localhost:8080/
#> <h1>Hello</h1>
curl localhost:8080/style.css
#> h1 { color: tomato; }
```

Rust reads and sends the files, so they load quickly even while R is busy.
At `/` you get `index.html`, and if there is no file for a path, doorbell uses your routes.

doorbell serves every file in the folder, including hidden ones such as `.Renviron`.
Keep public files in a folder of their own, and never serve the folder that your app is in.

## Tell browsers how long to keep files

By default, it's up to each browser how long to store a file, so people can get an old one for a while.
Set a header to choose the time yourself:

```r
router() |>
  route_static(
    "/assets",
    "www",
    headers = list("Cache-Control" = "public, max-age=86400")
  ) |>
  serve(port = 8080)
```

```sh
curl -sI localhost:8080/assets/style.css | grep -i cache-control
#> cache-control: public, max-age=86400
```

Use a long time only for files that you rename when you change them.
With `no-cache`, the browser checks for a new version each time.

## Private files

`route_static()` has no layers, so anybody can read those files.
For private files, use a route with `response_file()`, and look the file up in a list.
If you paste a path from the request into a file name, people can use `../` to read files outside the folder.

```r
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

`signed_in_only()` is the layer from [Sessions and sign-in](sessions.md).

## Apps with a router in the browser

In a React app, you often have to send `index.html` for every path.
Use `route_fallback()` for that:

```r
router() |>
  route_static("/", "www") |>
  route_fallback(\(req) response_file("www/index.html")) |>
  serve(port = 8080)
```

```sh
curl localhost:8080/settings/profile
#> <h1>Hello</h1>
```

## Serve one folder

To look at a folder of files without an app, call `runStaticServer("www")`.
