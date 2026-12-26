# Benchmark server. Usage:
#   Rscript bench/server.R <doorbell|httpuv> <port> <service|later>
#
# `service` drives the server with service(0) (R blocks waiting for
# requests); `later` spins the later event loop, which is what an idle R
# console does.

# run.sh and stress.sh set this to a build with optimizations.
build <- Sys.getenv("DOORBELL_SOURCE")
if (nzchar(build)) {
  pkgload::load_all(build, compile = FALSE, quiet = TRUE)
}

args <- commandArgs(trailingOnly = TRUE)
impl <- args[[1]]
port <- as.integer(args[[2]])
mode <- if (length(args) >= 3) args[[3]] else "service"

ns <- asNamespace(if (impl == "router") "doorbell" else impl)
site <- system.file("example-static-site", package = "doorbell")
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

if (impl == "router") {
  news <- ns$event_channel(capacity = 4096L)
  app_router <- ns$router() |>
    ns$route("GET", "/", \() "Hello world!") |>
    ns$route("GET", "/header", function(req) {
      ua <- req$header("user-agent")
      if (is.null(ua)) "none" else ua
    }) |>
    ns$route("GET", "/big", \() payload) |>
    ns$route("POST", "/echo", function(req) {
      as.character(req$body_length())
    }) |>
    ns$route("GET", "/json", function(req) {
      ns$response(
        yyjsonr::write_json_raw(datasets::penguins),
        content_type = "application/json"
      )
    }) |>
    ns$route("GET", "/fixed", "Hello world!") |>
    ns$route("GET", "/news", news) |>
    ns$route("POST", "/publish", function(req) {
      as.character(news$publish(rawToChar(req$body_raw())))
    }) |>
    ns$route(
      "GET",
      "/hello-cached",
      \() "Hello world!",
      cache = 60
    ) |>
    ns$route(
      "GET",
      "/json-cached",
      function(req) {
        ns$response(
          yyjsonr::write_json_raw(datasets::penguins),
          content_type = "application/json"
        )
      },
      cache = 60
    ) |>
    ns$route_static("/static", site)
  s <- ns$serve(app_router, port = port, block = FALSE)
} else {
  s <- ns$startServer("127.0.0.1", port, app)
}

# DOORBELL_PROF=out.prof records an R profile; summarise with
# Rscript bench/profile.R out.prof
prof <- Sys.getenv("DOORBELL_PROF")
if (nzchar(prof)) {
  Rprof(prof, interval = 0.001, gc.profiling = TRUE)
  seconds <- as.numeric(Sys.getenv("DOORBELL_PROF_SECONDS", "10"))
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
  repeat {
    later::run_now(1)
  }
} else {
  ns$service(0)
}
