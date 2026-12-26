# A small Shiny app, on httpuv or (masked) doorbell. Usage:
#   Rscript bench/shiny.R <httpuv|doorbell> <port>
args <- commandArgs(trailingOnly = TRUE)
impl <- args[[1]]
port <- as.integer(args[[2]])

library(shiny)
if (impl == "doorbell-cache") {
  doorbell::mask_shiny(cache_page = 60)
} else if (impl == "doorbell") {
  doorbell::mask_shiny()
}

ui <- fluidPage(
  titlePanel("Benchmark"),
  sliderInput("n", "n", 1, 100, 50),
  plotOutput("plot")
)
runApp(
  shinyApp(ui, function(input, output, session) {
    output$plot <- renderPlot(hist(rnorm(input$n)))
  }),
  port = port,
  launch.browser = FALSE,
  quiet = TRUE
)
