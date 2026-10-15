# Benchmark server. Usage:
#   Rscript bench/server.R <httprs|httpuv> <port> <service|later>
#
# `service` drives the server with service(0) (R blocks waiting for
# requests); `later` spins the later event loop, which is what an idle R
# console does.

args <- commandArgs(trailingOnly = TRUE)
impl <- args[[1]]
port <- as.integer(args[[2]])
mode <- if (length(args) >= 3) args[[3]] else "service"

ns <- asNamespace(impl)
site <- system.file("example-static-site", package = "httprs")
payload <- paste(rep("x", 10000), collapse = "")

app <- list(
  call = function(req) {
    path <- req$PATH_INFO
    if (path == "/header") {
      body <- req$HTTP_USER_AGENT
      if (is.null(body)) body <- "none"
    } else if (path == "/echo") {
      body <- as.character(length(req$rook.input$read()))
    } else if (path == "/big") {
      body <- payload
    } else if (path == "/json") {
      return(list(
        status = 200L,
        headers = list("Content-Type" = "application/json"),
        body = yyjsonr::write_json_raw(datasets::penguins)
      ))
    } else {
      body <- "Hello world!"
    }
    list(
      status = 200L,
      headers = list("Content-Type" = "text/plain"),
      body = body
    )
  },
  staticPaths = list("/static" = site)
)

s <- ns$startServer("127.0.0.1", port, app)

# HTTPRS_PROF=out.prof records an R profile; summarise with
# Rscript bench/profile.R out.prof
prof <- Sys.getenv("HTTPRS_PROF")
if (nzchar(prof)) {
  Rprof(prof, interval = 0.001)
  seconds <- as.numeric(Sys.getenv("HTTPRS_PROF_SECONDS", "10"))
  later::later(
    function() {
      Rprof(NULL)
      quit(save = "no")
    },
    seconds
  )
}
message(impl, " listening on ", port, " (", mode, ")")

if (mode == "later") {
  repeat later::run_now(1)
} else {
  ns$service(0)
}
