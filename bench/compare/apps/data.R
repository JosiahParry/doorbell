# What every app sends. `site` is a directory with a file to serve.
args <- commandArgs(trailingOnly = TRUE)
port <- as.integer(args[[1]])
site <- args[[2]]

person <- list(id = 1L, name = "Ada", tags = c("maths", "engines"))
cars <- mtcars
rownames(cars) <- NULL

# 32 bytes for the session cookies.
key <- strrep("0123456789abcdef", 4)

# A second R process does the slow work.
mirai::daemons(1)
slow <- \() {
  mirai::mirai({
    Sys.sleep(0.25)
    "done"
  })
}
