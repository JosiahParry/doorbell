# Static files

Serve a website, images, and downloads

Doorbell can serve static files and content directly without using R.
This frees up R to do computation when it is needed.

## Directories & assets

Use the `route_static()` function serves an **entire directory** at a given path.
Note that _every single file_ in the provided directory will be accessible.

:::{.callout-warning}
## Sensitive files

Do not include sensitive files in any directory that is served from `route_static()`.
Middleware and layers do not apply to static routes.
:::

```r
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



## Caching

By default, browsers will cache requests for one full day.
You can use the `max_age` argument to change how long files are cached by the browser.
This is distinctly different than using the `cache` argument on a router in that the `max_age` is caching client-side and the `cache` argument is server-side.

For example, to refresh the cache every hour set  `max_age = 3600`.

```r
router() |>
  route_static("/assets", "www", max_age = 3600) |>
  serve(port = 8080)
```

```sh
curl -sI localhost:8080/assets/style.css | grep -i cache-control
#> cache-control: public, max-age=3600
```

## Private files

One of the drawbacks of static directories is that `route_static()` cannot apply layers (middleware) to those routes.

For private or sensitive files, use `response_file()` to create a custom response for a given file.

:::{.callout-danger}
Never build a file name from the request, because people can use `../` to read files outside the folder.
:::


```r
available_datasets <- c("penguins", "cars", "iris")

# handler to send a dataset as a file
send_dataset <- function(req) {
  name <- req$params$name

  # check the filename
  if (!name %in% available_datasets) {
    abort_request(
      404L,
      list(
        error = sprintf(
          "expected one of `penguins`, `cars`, or `iris` found `%s`",
          name
        )
      )
    )
  }

  # create a temp file
  tmp <- tempfile(name, fileext = ".csv")

  # write the file
  switch(
    name,
    "penguins" = write.csv(penguins, tmp),
    "cars" = write.csv(mtcars, tmp),
    "iris" = write.csv(iris, tmp),
  )

  response_file(
    tmp,
    download = paste0(name, ".csv")
  )
}

router() |>
  route_get(
    "/dataset/{name}",
    send_dataset
    # add a layer to for authentication
    # layers = list(signed_in_only)
  ) |>
  serve()
```


