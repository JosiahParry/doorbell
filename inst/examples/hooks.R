# Hooks that log requests and check a token, and CORS for a browser app on
# another site.
#
#   Rscript -e 'source(system.file("examples/hooks.R", package = "doorbell"))'
#
#   curl -i localhost:8080/health
#   curl -i localhost:8080/admin/cars
#   curl -i localhost:8080/admin/cars -H 'authorization: Bearer secret'

library(doorbell)

token <- Sys.getenv("API_TOKEN", "secret")

check_token <- function(req) {
  if (!identical(req$header("authorization"), paste("Bearer", token))) {
    respond_json(list(error = "Unauthorized"), status = 401L)
  }
}

log_request <- function(req, response) {
  ms <- 1000 * req$elapsed()
  message(sprintf(
    "%s %s %i %.1f ms",
    req$method(),
    req$path(),
    response$status,
    ms
  ))
}

admin <- router() |>
  on_request(check_token) |>
  route_get("/cars", \() head(mtcars))

app <- router() |>
  route_get("/health", "ok") |>
  nest_router("/admin", admin) |>
  on_response(log_request) |>
  allow_cors("https://example.com")

serve(app, port = 8080)
