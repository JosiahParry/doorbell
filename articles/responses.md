# Responses and errors

``` r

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

``` sh
curl localhost:8080/plants/1
#> {"name":"Fern"}
curl localhost:8080/plants/9
#> {"error":"No such plant"}
curl localhost:8080/broken
#> {"error":"Something broke"}
```

## What a handler can return

| Value                         | Response                             |
|-------------------------------|--------------------------------------|
| a character vector            | text, with one line for each element |
| a list, data frame, or number | JSON                                 |
| tags from htmltools           | HTML                                 |
| a raw vector                  | bytes                                |
| `NULL`                        | empty, with status 204               |
| a promise                     | its value, when it’s ready           |

In JSON, `1L` becomes `1`, and `1` becomes `1.0`. A data frame loses its
row names, so add them as a column if clients need them.

A vector of length one is a single value. Wrap it in
[`I()`](https://rdrr.io/r/base/AsIs.html) to make it an array:

``` r

router() |>
  route_get("/one", \() list(tags = "a")) |>
  route_get("/array", \() list(tags = I("a"))) |>
  serve(port = 8080)
```

``` sh
curl localhost:8080/one
#> {"tags":"a"}
curl localhost:8080/array
#> {"tags":["a"]}
```

## Status, headers, and cookies

[`response()`](https://josiahparry.github.io/doorbell/reference/response.md)
sets the status and the content type.
[`set_header()`](https://josiahparry.github.io/doorbell/reference/set_header.md),
[`set_cookie()`](https://josiahparry.github.io/doorbell/reference/set_header.md),
and
[`delete_cookie()`](https://josiahparry.github.io/doorbell/reference/set_header.md)
change a response, or any value you can return:

``` r

remember_theme <- function(req) {
  redirect("/", status = 303L) |>
    set_cookie("theme", req$body$theme, max_age = 86400)
}
```

After a form, redirect with status 303. The browser then loads the next
page with `GET`, and a reload doesn’t send the form again.

For HTML as a string, name the type with
`response(page, content_type = "text/html")`. Escape what users wrote
with
[`htmltools::htmlEscape()`](https://rstudio.github.io/htmltools/reference/htmlEscape.html),
or build the page from htmltools tags, which do that for you. Put
`HTML("<!doctype html>")` before `tags$html()` in a
[`tagList()`](https://rstudio.github.io/htmltools/reference/tagList.html),
because doorbell doesn’t add it and browsers use old layout rules
without it.

## Files and plots

[`response_file()`](https://josiahparry.github.io/doorbell/reference/response.md)
sends a file without reading it into R. Its `download` argument makes
the browser save the file.

``` r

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

``` sh
curl -s -o plot.png -w '%{content_type}\n' localhost:8080/plot.png
#> image/png
```

## Errors

Use
[`abort_request()`](https://josiahparry.github.io/doorbell/reference/abort_request.md)
when the client made the mistake. It stops the handler from any depth,
so a function such as `find_plant()` can call it for you.

An error in your code sends status 500 without the message, because the
message can contain private details. doorbell prints the message in the
R console.
[`set_error_handler()`](https://josiahparry.github.io/doorbell/reference/set_error_handler.md)
replaces that response, for example to send JSON or to log more.
