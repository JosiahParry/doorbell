# A plumber2 API, on httpuv or (masked) httprs. Usage:
#   Rscript bench/plumber2.R <httpuv|httprs> <port>
args <- commandArgs(trailingOnly = TRUE)
impl <- args[[1]]
port <- as.integer(args[[2]])

library(plumber2)
if (impl == "httprs") {
  httprs::mask_plumber2()
}

api() |>
  api_get("/hello", function() "Hello world!") |>
  api_get("/penguins", function() datasets::penguins) |>
  api_run(port = port, block = TRUE, showcase = FALSE, silent = TRUE)
