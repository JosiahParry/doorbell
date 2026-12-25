# Middleware that logs requests and checks a token, and CORS for a browser app
# on another site.
#
#   Rscript -e 'source(system.file("examples/middleware.R", package = "doorbell"))'
#
#   curl -i localhost:8080/health
#   curl -i localhost:8080/admin/cars
#   curl -i localhost:8080/admin/cars -H 'authorization: Bearer secret'

library(doorbell)

log_request <- function(req, forward) {
  start <- Sys.time()
  response <- forward()
  ms <- as.numeric(difftime(Sys.time(), start, units = "secs")) * 1000
  message(sprintf("%s %s %.1f ms", req$method(), req$path(), ms))
  response
}

token <- Sys.getenv("API_TOKEN", "secret")

check_token <- function(req, forward) {
  if (!identical(req$header("authorization"), paste("Bearer", token))) {
    return(respond_json(list(error = "Unauthorized"), status = 401L))
  }
  forward()
}

admin <- router() |>
  add_middleware(log_request) |>
  add_middleware(check_token) |>
  route_get("/cars", \() head(mtcars))

app <- router() |>
  route_get("/health", "ok") |>
  mount("/admin", admin) |>
  allow_cors("https://example.com")

serve(app, port = 8080)
