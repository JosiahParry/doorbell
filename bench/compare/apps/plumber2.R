source("data.R")
library(plumber2)

text <- get_serializers("text")
json <- get_serializers("unboxedJSON")

api(port = port, doc_type = NULL) |>
  api_session_cookie(key) |>
  api_get("/text", \() "Hello world!", text) |>
  api_get("/json", \() person, json) |>
  api_get("/cars", \() cars, json) |>
  api_get("/users/<id>", \(id, query) list(id = id, q = query$q), json) |>
  api_post("/sum", \(body) list(total = sum(body$values)), json) |>
  api_get(
    "/session/visits",
    \(request) {
      visits <- if (is.null(request$session$visits)) {
        1
      } else {
        request$session$visits + 1
      }
      request$session$visits <- visits
      paste("Visits:", visits)
    },
    text
  ) |>
  api_get("/slow", \() slow(), text) |>
  api_statics("/static", site) |>
  api_run(block = TRUE, showcase = FALSE, silent = TRUE)
