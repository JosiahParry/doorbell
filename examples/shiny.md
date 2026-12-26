# shiny.R

An ordinary Shiny app on doorbell. 'Rust' keeps the page for a minute, so only the first visitor waits for R to render it.

```r
# An ordinary Shiny app on doorbell. 'Rust' keeps the page for a minute, so
# only the first visitor waits for R to render it.
#
#   Rscript -e 'source(system.file("examples/shiny.R", package = "doorbell"))'

library(shiny)

doorbell::mask_shiny(cache_page = 60)

ui <- fluidPage(
  sliderInput("n", "Points", 10, 500, 100),
  plotOutput("plot")
)

server <- function(input, output) {
  output$plot <- renderPlot(plot(rnorm(input$n), rnorm(input$n)))
}

runApp(shinyApp(ui, server), port = 8080)
```

