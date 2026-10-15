# A plumber2 API, on httpuv or (masked) doorbell. Usage:
#   Rscript bench/plumber2.R <httpuv|doorbell> <port>
args <- commandArgs(trailingOnly = TRUE)
impl <- args[[1]]
port <- as.integer(args[[2]])

library(plumber2)
if (impl == "doorbell") {
  doorbell::mask_plumber2()
}

app <- api() |>
  api_get("/hello", function() "Hello world!") |>
  api_get("/penguins", function() datasets::penguins) |>
  api_get("/penguins-cached", function() datasets::penguins) |>
  api_get("/hello-cached", function() "Hello world!")

if (impl == "doorbell") {
  app <- app |>
    doorbell::api_cache("GET", "/penguins-cached", 60) |>
    doorbell::api_cache("GET", "/hello-cached", 60)
}

api_run(app, port = port, block = TRUE, showcase = FALSE, silent = TRUE)
