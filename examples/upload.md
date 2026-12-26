# upload.R

Upload a CSV file and see what is in it, and download a data frame as CSV.

```r
# Upload a CSV file and see what is in it, and download a data frame as CSV.
#
#   Rscript -e 'source(system.file("examples/upload.R", package = "doorbell"))'
#
# Open http://127.0.0.1:8080, or use curl:
#
#   curl -O localhost:8080/airquality.csv
#   curl localhost:8080/ -F file=@airquality.csv
#
# The packages: pak::pak("ricochet-rs/basecoat").

library(doorbell)
library(basecoat)
library(htmltools)

# doorbell rejects a larger upload without calling R.
options(doorbell.max_body_bytes = 10 * 1024^2)

read_upload <- function(req) {
  file <- if (is.list(req$body)) req$body$file
  if (!is.list(file) || length(file$content) == 0) {
    stop("Choose a file first.")
  }
  # An upload is a list of `name`, `type`, and `content`, a raw vector.
  # R can't put a zero byte in a string, and text files have none.
  if (any(file$content == 0)) {
    stop("This is not a text file.")
  }
  text <- rawToChar(file$content)
  if (!validUTF8(text)) {
    stop("Save the file as UTF-8.")
  }
  data <- utils::read.csv(text = text, check.names = FALSE)
  if (nrow(data) == 0) {
    stop("The file has no rows.")
  }
  data
}

describe_column <- function(x) {
  if (is.numeric(x) && !all(is.na(x))) {
    paste(
      c("min", "median", "max"),
      signif(quantile(x, c(0, 0.5, 1), na.rm = TRUE), 4),
      collapse = ", "
    )
  } else {
    paste(length(unique(x)), "different values")
  }
}

page <- function(..., status = 200L) {
  form <- tags$form(
    method = "post",
    action = "/",
    enctype = "multipart/form-data",
    class = "flex flex-col gap-4",
    bc_input(
      id = "file",
      label = "CSV file, up to 10 MB",
      type = "file",
      accept = ".csv,text/csv",
      required = TRUE
    ),
    tags$div(
      class = "flex flex-wrap gap-2",
      bc_button("Upload", type = "submit"),
      tags$a(
        class = "btn",
        `data-variant` = "outline",
        href = "/airquality.csv",
        "Download an example"
      )
    )
  )
  body <- bc_page_navbar(
    tags$div(
      class = "mx-auto flex max-w-2xl flex-col gap-6 p-8",
      tags$h1(class = "text-3xl font-semibold", "What is in this file?"),
      form,
      ...
    ),
    title = "doorbell",
    href = "/"
  )
  response(
    bc_page(body, title = "Upload a CSV file"),
    status = status,
    content_type = "text/html"
  )
}

show_summary <- function(req) {
  data <- tryCatch(read_upload(req), error = identity)
  if (inherits(data, "error")) {
    return(page(
      status = 422L,
      bc_alert(
        title = "Can't read the file",
        description = conditionMessage(data),
        variant = "destructive"
      )
    ))
  }
  rows <- lapply(names(data), function(name) {
    x <- data[[name]]
    tags$tr(
      tags$td(class = "font-medium", name),
      tags$td(class(x)[[1]]),
      tags$td(sum(is.na(x))),
      tags$td(describe_column(x))
    )
  })
  page(
    bc_card(
      bc_card_header(
        req$body$file$name,
        tags$p(paste(nrow(data), "rows,", ncol(data), "columns"))
      ),
      bc_card_body(
        tags$div(
          class = "overflow-x-auto",
          tags$table(
            class = "table",
            tags$thead(
              tags$tr(lapply(
                c("Column", "Type", "Missing", "Values"),
                tags$th
              ))
            ),
            tags$tbody(rows)
          )
        )
      )
    )
  )
}

download_example <- function() {
  response(airquality, content_type = "text/csv") |>
    set_header("Content-Disposition", "attachment; filename=airquality.csv")
}

write_csv <- function(data) {
  utils::capture.output(utils::write.csv(data, row.names = FALSE))
}

app <- router() |>
  register_content_type("text/csv", serialize = write_csv) |>
  route_get("/", page()) |>
  route_post("/", show_summary) |>
  route_get("/airquality.csv", download_example) |>
  route_static("/basecoat", system.file("basecoat", package = "basecoat"))

serve(app, port = 8080)
```

