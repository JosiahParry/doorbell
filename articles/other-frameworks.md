# Run other frameworks

``` r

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

These frameworks use the httpuv package as their server.
[`mask_shiny()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
replaces the functions that Shiny gets from httpuv, and the app itself
stays the same. Call it before you start the app.

| Framework | Call |
|----|----|
| Shiny | [`mask_shiny()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md) |
| plumber2 | [`mask_plumber2()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md) |
| fiery | [`mask_fiery()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md) |
| ambiorix | [`mask_ambiorix()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md) |
| another package that imports httpuv | `mask_httpuv("pkg")` |

[`unmask_httpuv()`](https://josiahparry.github.io/doorbell/reference/mask_httpuv.md)
puts the originals back.

## Shiny

doorbell serves the scripts, styles, and WebSocket of a Shiny app. Your
reactive code runs in R as before, so doorbell doesn’t make a slow
[`renderPlot()`](https://rdrr.io/pkg/shiny/man/renderPlot.html) faster.

If `ui` is the same for every visitor, `mask_shiny(cache_page = 60)`
keeps the page for a minute. Then only the first visitor waits for R to
build it.

## plumber2

``` r

library(plumber2)
library(doorbell)

mask_plumber2()

api() |>
  api_get("/cars", \() head(mtcars, 1)) |>
  api_cache("GET", "/cars", seconds = 60) |>
  api_respond("GET", "/health", "ok") |>
  api_run(port = 8080)
```

``` sh
curl localhost:8080/health
#> ok
```

[`api_cache()`](https://josiahparry.github.io/doorbell/reference/api_cache.md),
[`api_respond()`](https://josiahparry.github.io/doorbell/reference/api_cache.md),
and
[`api_channel()`](https://josiahparry.github.io/doorbell/reference/api_cache.md)
answer from Rust, before plumber2 sees the request. In a file with
annotations, `#* @cache 60` and `#* @sse` do the same for a route.

## fiery

``` r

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

``` sh
curl localhost:8080/
#> Hello from fiery
```

## ambiorix

``` r

library(ambiorix)

doorbell::mask_ambiorix()

app <- Ambiorix$new(port = 8080)
app$get("/", \(req, res) res$send("Hello from ambiorix"))
app$start()
```

``` sh
curl localhost:8080/
#> Hello from ambiorix
```

[`mask_ambiorix()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
changes httpuv for every package in the session.

## When to move to doorbell

Stay with your framework if the app works. You get the faster server
with one line.

Use
[`router()`](https://josiahparry.github.io/doorbell/reference/router.md)
for a new API or web app. It needs less code, and doorbell does more of
the work in Rust. If you use plumber, which has no mask function, read
[Coming from
plumber](https://josiahparry.github.io/doorbell/articles/from-plumber.md).
