# shiny.R

An ordinary Shiny app on doorbell, with the page cached for a minute.

```r
# An ordinary Shiny app on doorbell, with the page cached for a minute.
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

