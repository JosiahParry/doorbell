# htmx.R

Search as you type and change one row, without writing JavaScript. htmx sends the requests, and R answers with the piece of HTML that changes.

```r
# Search as you type and change one row, without writing JavaScript. htmx sends
# the requests, and R answers with the piece of HTML that changes.
#
#   Rscript -e 'source(system.file("examples/htmx.R", package = "doorbell"))'
#
# Open http://127.0.0.1:8080. The page loads htmx from a CDN, and the browser
# checks its hash.
#
# The packages: pak::pak("ricochet-rs/basecoat").

library(doorbell)
library(basecoat)
library(htmltools)

# All visitors share these rows, so everybody sees what one person saves.
cars <- data.frame(name = rownames(mtcars), mpg = mtcars$mpg, saved = FALSE)

# The pieces of HTML ----------------------------------------------------------

car_row <- function(i) {
  car <- cars[i, ]
  tags$tr(
    tags$td(class = "font-medium", car$name),
    tags$td(car$mpg),
    tags$td(
      class = "flex justify-end",
      bc_button(
        if (car$saved) "Saved" else "Save",
        # htmx keeps the focus on a new element with the same id.
        id = paste0("save-", i),
        variant = if (car$saved) "secondary" else "outline",
        `hx-post` = paste0("/cars/", i, "/save"),
        `hx-target` = "closest tr",
        `hx-swap` = "outerHTML"
      )
    )
  )
}

car_rows <- function(found) {
  if (length(found) == 0) {
    return(tags$tr(tags$td(colspan = 3, "No car has that name.")))
  }
  tagList(lapply(found, car_row))
}

# The handlers ----------------------------------------------------------------

search_cars <- function(req) {
  text <- tolower(paste(req$query$q, collapse = " "))
  car_rows(which(grepl(text, tolower(cars$name), fixed = TRUE)))
}

save_car <- function(req) {
  i <- match(req$params$id, seq_len(nrow(cars)))
  if (is.na(i)) {
    abort_request(404L)
  }
  cars$saved[[i]] <<- !cars$saved[[i]]
  car_row(i)
}

show_page <- function() {
  body <- bc_page_navbar(
    tags$div(
      class = "mx-auto flex max-w-2xl flex-col gap-6 p-8",
      tags$h1(class = "text-3xl font-semibold", "Cars"),
      bc_input(
        id = "q",
        label = "Search",
        type = "search",
        placeholder = "Merc",
        `hx-get` = "/cars",
        `hx-trigger` = "input changed delay:200ms",
        `hx-target` = "#cars"
      ),
      tags$table(
        class = "table",
        tags$thead(
          tags$tr(
            tags$th("Name"),
            tags$th("Miles per gallon"),
            tags$th(tags$span(class = "sr-only", "Save"))
          )
        ),
        tags$tbody(id = "cars", car_rows(seq_len(nrow(cars))))
      )
    ),
    title = "doorbell",
    href = "/"
  )
  htmx <- tags$script(
    src = "https://cdn.jsdelivr.net/npm/htmx.org@2.0.7/dist/htmx.min.js",
    integrity = paste0(
      "sha384-",
      "ZBXiYtYQ6hJ2Y0ZNoYuI+Nq5MqWBr+chMrS/RkXpNzQCApHEhOt2aY8EJgqwHLkJ"
    ),
    crossorigin = "anonymous"
  )
  response(
    bc_page(body, title = "Cars", head = htmx),
    content_type = "text/html"
  )
}

app <- router() |>
  route_get("/", show_page) |>
  route_get("/cars", search_cars) |>
  route_post("/cars/{id}/save", save_car) |>
  route_static("/basecoat", system.file("basecoat", package = "basecoat"))

serve(app, port = 8080)
```

