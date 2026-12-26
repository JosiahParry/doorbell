# errors.R

Error pages for people and JSON errors for programs. Visitors get a number to report, and you find the message under that number in the log.

```r
# Error pages for people and JSON errors for programs. Visitors get a number to
# report, and you find the message under that number in the log.
#
#   Rscript -e 'source(system.file("examples/errors.R", package = "doorbell"))'
#
# Open http://127.0.0.1:8080, or use curl:
#
#   curl -i localhost:8080/report
#   curl -i localhost:8080/nothing-here
#
# The packages: pak::pak("ricochet-rs/basecoat").

library(doorbell)
library(basecoat)
library(htmltools)

page <- function(title, ..., status = 200L) {
  body <- bc_page_navbar(
    tags$div(
      class = "mx-auto flex max-w-2xl flex-col gap-6 p-8",
      tags$h1(class = "text-3xl font-semibold", title),
      ...
    ),
    title = "doorbell",
    href = "/"
  )
  response(
    bc_page(body, title = title),
    status = status,
    content_type = "text/html"
  )
}

# Browsers send an `Accept` header for HTML, and curl and httr2 don't.
wants_page <- function(req) {
  grepl("text/html", req$header("accept") %||% "", fixed = TRUE)
}

show_problem <- function(req, status, title, text) {
  if (!wants_page(req)) {
    return(response(list(error = title, detail = text), status = status))
  }
  page(
    title,
    status = status,
    tags$p(class = "text-muted-foreground", text),
    tags$div(tags$a(class = "btn", href = "/", "Go to the home page"))
  )
}

# doorbell calls this when a handler or a layer fails. The message can contain
# secrets, so only log it.
handle_error <- function(req, error) {
  number <- paste(sample(c(0:9, letters[1:6]), 8, TRUE), collapse = "")
  message(number, " ", req$path(), ": ", conditionMessage(error))
  text <- paste("If it happens again, tell us this number:", number)
  show_problem(req, 500L, "Something went wrong", text)
}

handle_unknown_path <- function(req) {
  show_problem(req, 404L, "Page not found", "Check the address.")
}

home <- function() {
  page(
    "Error pages",
    tags$p(class = "text-muted-foreground", "Both links lead to an error."),
    tags$div(
      class = "flex flex-wrap gap-2",
      tags$a(class = "btn", href = "/report", "A report that fails"),
      tags$a(
        class = "btn",
        `data-variant` = "outline",
        href = "/nothing-here",
        "A page that doesn't exist"
      )
    )
  )
}

app <- router() |>
  route_get("/", home) |>
  route_get("/report", \() stop("can't connect to db.internal as admin")) |>
  route_fallback(handle_unknown_path) |>
  set_error_handler(handle_error) |>
  route_static("/basecoat", system.file("basecoat", package = "basecoat"))

serve(app, port = 8080)
```

