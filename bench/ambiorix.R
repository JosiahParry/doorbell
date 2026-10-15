# An ambiorix app, on httpuv or (masked) doorbell. Usage:
#   Rscript bench/ambiorix.R <httpuv|doorbell> <port>
args <- commandArgs(trailingOnly = TRUE)
impl <- args[[1]]
port <- as.integer(args[[2]])

library(ambiorix)
if (impl == "doorbell") {
  doorbell::mask_ambiorix()
}

app <- Ambiorix$new(host = "127.0.0.1", port = port, log = FALSE)
app$get("/", function(req, res) res$send("Hello world!"))
app$get("/users/:id", function(req, res) res$send(paste("user", req$params$id)))
app$start(open = FALSE)
