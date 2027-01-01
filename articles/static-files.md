# Static files

Serve a website, images, and downloads

Doorbell can serve static files and content directly without using R.
This frees up R to do computation when it is needed.

## Directories & assets

The `route_static()` function serves an **entire directory** at 

```{r}
library(doorbell)

# create folder to serve from
dir.create("www", showWarnings = FALSE)

# basic index.html file
txt <- r"{
<link rel="stylesheet" href="/style.css">
  <h1>Hello</h1>
}"

# save to file
writeLines(txt, "www/index.html")

# write css
writeLines("h1 { color: tomato; }", "www/style.css")

# serve static directory
app <- router() |>
  route_static("/", "www") |>
  route_get("/api/cars", \() head(mtcars, 1))

serve(app)
```

```sh
curl localhost:8080/
#> <link rel="stylesheet" href="/style.css">
#> <h1>Hello</h1>
curl localhost:8080/style.css
#> h1 { color: tomato; }
```

Files are served without R, so people can load them while R is busy.
The file for `/` is `index.html`.
If there is no file for a path, your routes are used.

Every file in the folder is public, including hidden ones such as `.Renviron`.
Never serve the folder that your app is in.

## C

## Tell browsers how long to keep files

Browsers keep a copy of each file for a day (86400 seconds) by default.
Use `max_age` to change how long, in seconds:

```r
router() |>
  route_static("/assets", "www", max_age = 3600) |>
  serve(port = 8080)
```

```sh
curl -sI localhost:8080/assets/style.css | grep -i cache-control
#> cache-control: public, max-age=3600
```

Use a long time only for files that you rename when you change them.
Use `max_age = 0` to have the browser check for a new version each time.

## Private files

You can't use layers with `route_static()`.
For private files, use a route with `response_file()`, and look the file up in a list.
Never build a file name from the request, because people can use `../` to read files outside the folder.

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

`signed_in_only()` is a layer that you write, such as one that checks a [session](../reference/add_sessions.md).

## Apps with a router in the browser

For a React app, use `route_fallback()` to send `index.html` for every other path:

```r
router() |>
  route_static("/", "www") |>
  route_fallback(\(req) response_file("www/index.html")) |>
  serve(port = 8080)
```

```sh
curl localhost:8080/settings/profile
#> <link rel="stylesheet" href="/style.css">
#> <h1>Hello</h1>
```

## Serve one folder

Call `runStaticServer("www")` to serve a folder without an app.
