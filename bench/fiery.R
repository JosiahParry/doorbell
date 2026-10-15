# fiery hello-world, on httpuv or (masked) httprs. Usage:
#   Rscript bench/fiery.R <httpuv|httprs> <port>
args <- commandArgs(trailingOnly = TRUE)
impl <- args[[1]]
port <- as.integer(args[[2]])

library(fiery)
if (impl == "httprs") {
  httprs::mask_httpuv("fiery")
}

app <- Fire$new(host = "127.0.0.1", port = port)
app$on("request", function(server, request, ...) {
  response <- request$respond()
  response$status <- 200L
  response$body <- "Hello world!"
  response$type <- "text/plain"
})
# HTTPRS_PROF=out.prof records an R profile for HTTPRS_PROF_SECONDS, then
# quits; summarise with Rscript bench/profile.R out.prof
prof <- Sys.getenv("HTTPRS_PROF")
if (nzchar(prof)) {
  Rprof(prof, interval = 0.001, gc.profiling = TRUE)
  seconds <- as.numeric(Sys.getenv("HTTPRS_PROF_SECONDS", "10"))
  later::later(
    function() {
      Rprof(NULL)
      quit(save = "no")
    },
    seconds
  )
}

app$ignite(block = TRUE, silent = TRUE)
