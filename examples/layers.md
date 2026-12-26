# layers.R

Layers that log requests and check a token, and CORS for a browser app on another site.

```r
# Layers that log requests and check a token, and CORS for a browser app on
# another site.
#
#   Rscript -e 'source(system.file("examples/layers.R", package = "doorbell"))'
#
#   curl -i localhost:8080/health
#   curl -i localhost:8080/admin/cars
#   curl -i localhost:8080/admin/cars -H 'authorization: Bearer secret'

library(doorbell)

token <- Sys.getenv("API_TOKEN", "secret")

check_token <- function(req) {
  if (!identical(req$header("authorization"), paste("Bearer", token))) {
    response(list(error = "Unauthorized"), status = 401L)
  }
}

log_request <- function(req) {
  message(req$method(), " ", req$path())
}

app <- router() |>
  route_get("/health", "ok") |>
  route_get(
    "/admin/cars",
    \() head(mtcars),
    layers = list(log_request, check_token)
  ) |>
  allow_cors("https://example.com")

serve(app, port = 8080)
```

