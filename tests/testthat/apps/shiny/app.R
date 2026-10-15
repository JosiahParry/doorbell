doorbell::mask_shiny(cache_page = 60)

shiny::shinyApp(
  shiny::fluidPage(shiny::textOutput("out")),
  function(input, output, session) {
    output$out <- shiny::renderText("hello from shiny")
  }
)
