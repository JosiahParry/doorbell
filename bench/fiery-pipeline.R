# Time and profile fiery's request pipeline without a server, using
# test_request(). Usage:
#   Rscript bench/fiery-pipeline.R [requests] [profile-file]
args <- commandArgs(trailingOnly = TRUE)
n <- if (length(args) >= 1) as.integer(args[[1]]) else 20000L
prof <- if (length(args) >= 2) args[[2]] else ""

library(fiery)

app <- Fire$new()
app$on("request", function(server, request, ...) {
  response <- request$respond()
  response$status <- 200L
  response$body <- "Hello world!"
  response$type <- "text/plain"
})

req <- fake_request("http://127.0.0.1:8080/")
for (i in 1:500) {
  app$test_request(req)
}

if (nzchar(prof)) {
  Rprof(prof, interval = 0.001)
}
elapsed <- system.time(
  for (i in seq_len(n)) {
    app$test_request(req)
  }
)[["elapsed"]]
if (nzchar(prof)) {
  Rprof(NULL)
}
cat(sprintf(
  "%d requests: %.1f us each, %.0f req/s\n",
  n,
  elapsed / n * 1e6,
  n / elapsed
))

# fiery's live path also creates a session id for every request without a
# fiery_id cookie, which test_request() skips.
key <- system.time(
  for (i in seq_len(n)) {
    reqres::random_key()
  }
)[["elapsed"]]
cat(sprintf("reqres::random_key(): %.1f us each\n", key / n * 1e6))
