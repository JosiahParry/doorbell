# Responses and errors

Set the status, the headers, and the format, and send your own error responses.

```r
library(doorbell)

plants <- list(`1` = list(name = "Fern"), `2` = list(name = "Cactus"))

find_plant <- function(req) {
  plant <- plants[[req$params$id]]
  if (is.null(plant)) {
    abort_request(404L, list(error = "No such plant"))
  }
  plant
}

add_plant <- function(req) {
  response(list(name = req$body$name), status = 201L) |>
    set_header("Location", "/plants/3")
}

show_error <- function(req, error) {
  message(req$path(), ": ", conditionMessage(error))
  response(list(error = "Something broke"), status = 500L)
}

app <- router() |>
  route_get("/plants/{id}", find_plant) |>
  route_post("/plants", add_plant) |>
  route_get("/broken", \() stop("The pump is off")) |>
  set_error_handler(show_error)

serve(app, port = 8080)
```

```sh
curl localhost:8080/plants/1
#> {"name":"Fern"}
curl localhost:8080/plants/9
#> {"error":"No such plant"}
curl localhost:8080/broken
#> {"error":"Something broke"}
```

## What a handler can return

| Value | Response |
| --- | --- |
| a character vector | text, with one line for each element |
| a list, data frame, or number | JSON |
| tags from htmltools | HTML |
| a raw vector | bytes |
| `NULL` | empty, with status 204 |
| a promise | its value, when it's ready |

In JSON, `1L` is `1`, and `1` is `1.0`.
Row names of a data frame aren't included, so add a column to send them.

A vector of length one is a single value.
Wrap it in `I()` to send an array:

```r
router() |>
  route_get("/one", \() list(tags = "a")) |>
  route_get("/array", \() list(tags = I("a"))) |>
  serve(port = 8080)
```

```sh
curl localhost:8080/one
#> {"tags":"a"}
curl localhost:8080/array
#> {"tags":["a"]}
```

## Status, headers, and cookies

Set the status and the content type with `response()`.
Use `set_header()`, `set_cookie()`, and `delete_cookie()` on a response, or on any value you can return:

```r
remember_theme <- function(req) {
  redirect("/", status = 303L) |>
    set_cookie("theme", req$body$theme, max_age = 86400)
}
```

After a form, redirect with status 303, so that people can reload the page without sending the form again.

Send an HTML string with `response(page, content_type = "text/html")`.
Escape what users wrote with `htmltools::htmlEscape()`, or build the page from htmltools tags, where text is always escaped.
For a whole page from tags, put `HTML("<!doctype html>")` before `tags$html()` in a `tagList()`.

## Files and plots

Use `response_file()` to send a file without reading it into R.
Set `download` to have the browser save the file.

```r
plot_cars <- function() {
  file <- tempfile(fileext = ".png")
  png(file)
  plot(mtcars$wt, mtcars$mpg)
  dev.off()
  image <- readBin(file, "raw", file.size(file))
  unlink(file)
  response(image, content_type = "image/png")
}

router() |>
  route_get("/plot.png", plot_cars) |>
  route_get("/license", \() response_file(file.path(R.home("doc"), "COPYING"))) |>
  serve(port = 8080)
```

```sh
curl -s -o plot.png -w '%{content_type}\n' localhost:8080/plot.png
#> image/png
```

## Errors

Call `abort_request()` to reject a request, in the handler or in any function you call there.

If your code fails, the client gets a plain 500 response, and you get the error message in the R console.
Use `set_error_handler()` to send another response or to log more.
Don't send the error message to clients, because it can contain private details.
