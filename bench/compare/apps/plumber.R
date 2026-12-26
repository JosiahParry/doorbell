source("data.R")
library(plumber)

text <- serializer_text()
json <- serializer_unboxed_json()

count_visit <- function(req) {
  visits <- if (is.null(req$session$visits)) 1 else req$session$visits + 1
  req$session$visits <- visits
  paste("Visits:", visits)
}

# pr_cookie() only works on the outer router.
pr() |>
  pr_cookie(key, name = "session") |>
  pr_get("/text", \() "Hello world!", serializer = text) |>
  pr_get("/json", \() person, serializer = json) |>
  pr_get("/cars", \() cars, serializer = json) |>
  pr_get("/users/<id>", \(id, q) list(id = id, q = q), serializer = json) |>
  pr_post("/sum", \(values) list(total = sum(values)), serializer = json) |>
  pr_get("/session/visits", count_visit, serializer = text) |>
  pr_get("/slow", \() slow(), serializer = text) |>
  pr_static("/static", site) |>
  pr_run(port = port, docs = FALSE, quiet = TRUE)
