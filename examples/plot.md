# plot.R

A ggplot2 plot as PNG or SVG. R draws each plot once, and doorbell sends it from memory for the next five minutes.

```r
# A ggplot2 plot as PNG or SVG. R draws each plot once, and doorbell sends it
# from memory for the next five minutes.
#
#   Rscript -e 'source(system.file("examples/plot.R", package = "doorbell"))'
#
# Open http://127.0.0.1:8080, or use curl:
#
#   curl -o plot.png 'localhost:8080/plot.png?cut=Ideal'
#   curl -o plot.svg 'localhost:8080/plot.svg?cut=Ideal'
#
# The packages: install.packages(c("ggplot2", "svglite")) and
# pak::pak("ricochet-rs/basecoat").

library(doorbell)
library(basecoat)
library(htmltools)
library(ggplot2)

cuts <- levels(diamonds$cut)

read_cut <- function(req) {
  cut <- req$query$cut %||% "Ideal"
  if (!rlang::is_string(cut) || !cut %in% cuts) {
    text <- paste("Use one of", paste(cuts, collapse = ", "))
    abort_request(400L, list(error = text))
  }
  cut
}

# The plot is written to a file, so read the bytes back for the response.
draw_plot <- function(req, device, content_type) {
  cut <- read_cut(req)
  plot <- ggplot(diamonds[diamonds$cut == cut, ], aes(price)) +
    geom_histogram(bins = 40, fill = "#2563eb") +
    labs(x = "Price in dollars", y = "Diamonds") +
    theme_minimal(base_size = 14) +
    theme(plot.margin = margin(10, 25, 10, 10))
  file <- tempfile()
  on.exit(unlink(file))
  ggsave(file, plot, device = device, width = 7, height = 4, dpi = 200)
  response(readBin(file, "raw", file.size(file)), content_type = content_type)
}

draw_png <- \(req) draw_plot(req, "png", "image/png")
draw_svg <- \(req) draw_plot(req, "svg", "image/svg+xml")

show_page <- function(req) {
  cut <- read_cut(req)
  options <- lapply(cuts, function(name) {
    tags$option(value = name, selected = if (name == cut) NA, name)
  })
  link <- \(file) paste0(file, "?cut=", encodeURIComponent(cut))
  body <- bc_page_navbar(
    tags$div(
      class = "mx-auto flex max-w-2xl flex-col gap-6 p-8",
      tags$h1(class = "text-3xl font-semibold", "Diamond prices"),
      tags$form(
        class = "field",
        tags$label(`for` = "cut", "Cut"),
        tags$select(
          id = "cut",
          name = "cut",
          class = "select",
          onchange = "this.form.submit()",
          options
        )
      ),
      tags$img(
        src = link("/plot.png"),
        class = "w-full rounded-lg border",
        width = 1400,
        height = 800,
        style = "height: auto",
        alt = paste("Histogram of the prices of diamonds with the cut", cut)
      ),
      tags$div(
        class = "flex gap-2",
        tags$a(class = "btn", href = link("/plot.png"), download = NA, "PNG"),
        tags$a(
          class = "btn",
          `data-variant` = "outline",
          href = link("/plot.svg"),
          download = NA,
          "SVG"
        )
      )
    ),
    title = "doorbell",
    href = "/"
  )
  response(bc_page(body, title = "Diamond prices"), content_type = "text/html")
}

app <- router() |>
  route_get("/", show_page) |>
  route_get("/plot.png", draw_png, cache = 300) |>
  route_get("/plot.svg", draw_svg, cache = 300) |>
  route_static("/basecoat", system.file("basecoat", package = "basecoat"))

serve(app, port = 8080)
```

