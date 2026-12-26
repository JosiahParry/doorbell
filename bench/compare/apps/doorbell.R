source("data.R")
pkgload::load_all(Sys.getenv("DOORBELL_SOURCE"), compile = FALSE, quiet = TRUE)

count_visit <- function(req) {
  visits <- (req$session$visits %||% 0) + 1
  paste("Visits:", visits) |> set_session(visits = visits)
}

router() |>
  add_sessions(key = key) |>
  route_get("/text", \() "Hello world!") |>
  route_get("/json", \() person) |>
  route_get("/cars", \() cars) |>
  route_get("/users/{id}", \(req) list(id = req$params$id, q = req$query$q)) |>
  route_post("/sum", \(req) list(total = sum(req$body$values))) |>
  route_get("/session/visits", count_visit) |>
  route_get("/slow", \() slow()) |>
  route_static("/static", site) |>
  serve(port = port)
