# A small Shiny app, on httpuv or (masked) httprs. Usage:
#   Rscript bench/shiny.R <httpuv|httprs> <port>
args <- commandArgs(trailingOnly = TRUE)
impl <- args[[1]]
port <- as.integer(args[[2]])

library(shiny)
if (impl == "httprs-cache") {
  httprs::mask_shiny(cache_page = 60)
} else if (impl == "httprs") {
  httprs::mask_shiny()
}

ui <- fluidPage(
  titlePanel("Benchmark"),
  sliderInput("n", "n", 1, 100, 50),
  plotOutput("plot")
)
server <- function(input, output, session) {
  output$plot <- renderPlot(hist(rnorm(input$n)))
}

runApp(shinyApp(ui, server), port = port, launch.browser = FALSE, quiet = TRUE)
