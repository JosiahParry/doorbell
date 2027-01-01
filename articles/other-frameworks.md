# Run other frameworks

Run a Shiny, plumber2, fiery, or ambiorix app on doorbell without changing it.

```r
library(shiny)

doorbell::mask_shiny()

ui <- fluidPage(
  sliderInput("n", "Points", 10, 500, 100),
  plotOutput("plot")
)

server <- function(input, output) {
  output$plot <- renderPlot(plot(rnorm(input$n), rnorm(input$n)))
}

runApp(shinyApp(ui, server), port = 8080)
```

Call `mask_shiny()` before you start the app.
You don't have to change the app.

| Framework | Call |
| --- | --- |
| Shiny | `mask_shiny()` |
| plumber2 | `mask_plumber2()` |
| fiery | `mask_fiery()` |
| ambiorix | `mask_ambiorix()` |
| another package that imports httpuv | `mask_httpuv("pkg")` |

Call `unmask_httpuv()` to go back to httpuv.

## Shiny

Your reactive code isn't faster on doorbell, so a slow `renderPlot()` is still slow.

If `ui` is the same for every visitor, use `mask_shiny(cache_page = 60)` to build the page at most once a minute.

## plumber2

```r
library(plumber2)
library(doorbell)

mask_plumber2()

api() |>
  api_get("/cars", \() head(mtcars, 1)) |>
  api_cache("GET", "/cars", seconds = 60) |>
  api_respond("GET", "/health", "ok") |>
  api_run(port = 8080)
```

```sh
curl localhost:8080/health
#> ok
```

Use `api_cache()`, `api_respond()`, and `api_channel()` to send responses without calling plumber2.
In an annotated file, write `#* @cache 60` or `#* @sse` above a route.

## fiery

```r
library(fiery)

doorbell::mask_fiery()

app <- Fire$new(host = "127.0.0.1", port = 8080)
app$on("request", function(server, request, ...) {
  response <- request$respond()
  response$status <- 200L
  response$type <- "text/plain"
  response$body <- "Hello from fiery"
})
app$ignite()
```

```sh
curl localhost:8080/
#> Hello from fiery
```

## ambiorix

```r
library(ambiorix)

doorbell::mask_ambiorix()

app <- Ambiorix$new(port = 8080)
app$get("/", \(req, res) res$send("Hello from ambiorix"))
app$start()
```

```sh
curl localhost:8080/
#> Hello from ambiorix
```

With `mask_ambiorix()`, you replace httpuv for every package in the session.

## When to move to doorbell

If your app works, keep the framework.
For a new API or web app, use `router()`.

There is no mask function for plumber.
Read [Coming from plumber](from-plumber.md) instead.
