# Compare doorbell with other R web frameworks:
#   Rscript bench/compare/run.R [rounds] [seconds]
#
# Each round starts every server once and lasts about 65 seconds. The script
# writes results.csv, and tables.R puts the medians in bench/README.md.
args <- as.numeric(commandArgs(trailingOnly = TRUE))
rounds <- if (length(args) >= 1) args[[1]] else 5
seconds <- if (length(args) >= 2) args[[2]] else 1

here <- normalizePath(dirname(sub(
  "--file=",
  "",
  grep("--file=", commandArgs(), value = TRUE)
)))
setwd(here)

frameworks <- c(
  "doorbell",
  "httpuv",
  "plumber",
  "plumber2",
  "fiery",
  "ambiorix"
)
port <- 8380L
url <- paste0("http://127.0.0.1:", port)

site <- tempfile("site")
dir.create(site)
page <- strrep("A line of text in a static file.\n", 310)
cat(page, file = file.path(site, "page.txt"))

numbers <- '{"values":[1,2,3.5]}'
cars <- mtcars
rownames(cars) <- NULL

# `body` is what every framework must answer.
cases <- list(
  text = list(path = "/text", body = "Hello world!"),
  json = list(
    path = "/json",
    body = list(id = 1L, name = "Ada", tags = c("maths", "engines"))
  ),
  data_frame = list(path = "/cars", body = cars),
  parameters = list(
    path = "/users/42?q=tea",
    body = list(id = "42", q = "tea")
  ),
  post_json = list(path = "/sum", post = numbers, body = list(total = 6.5)),
  static_file = list(path = "/static/page.txt", body = page),
  session = list(path = "/session/visits", body = "Visits: 2"),
  one_connection = list(
    path = "/text",
    body = "Hello world!",
    connections = 1
  ),
  beside_slow = list(path = "/text", body = "Hello world!", slow = TRUE)
)
no_sessions <- c("httpuv", "ambiorix")

read_cookies <- function(response) {
  headers <- curl::parse_headers_list(response$headers)
  cookies <- unlist(headers[names(headers) == "set-cookie"])
  paste(sub(";.*", "", cookies), collapse = "; ")
}

fetch <- function(case, cookie = "") {
  handle <- curl::new_handle(timeout = 10)
  curl::handle_setheaders(
    handle,
    Cookie = cookie,
    `Content-Type` = "application/json"
  )
  if (!is.null(case$post)) {
    curl::handle_setopt(handle, copypostfields = case$post)
  }
  curl::curl_fetch_memory(paste0(url, case$path), handle)
}

# Stop unless the server sends the expected payload. Returns the cookies that a
# browser sends with its next request.
check <- function(framework, name, case) {
  cookie <- read_cookies(fetch(case))
  response <- fetch(case, cookie)
  body <- rawToChar(response$content)
  if (is.list(case$body)) {
    body <- yyjsonr::read_json_str(body)
  }
  if (response$status_code != 200 || !isTRUE(all.equal(body, case$body))) {
    stop(framework, " sent something else for ", name)
  }
  cookie
}

oha <- function(case, cookie, connections, amount, ...) {
  c(
    "--no-tui",
    "--output-format=json",
    c("-c", connections),
    amount,
    # Some frameworks compress and others don't, so ask for plain bytes.
    c("-H", "Accept-Encoding: identity"),
    if (nzchar(cookie)) c("-H", paste("Cookie:", cookie)),
    if (!is.null(case$post)) {
      c("-m", "POST", "-T", "application/json", "-d", case$post)
    },
    paste0(url, case$path)
  )
}

measure <- function(case, cookie) {
  connections <- if (is.null(case$connections)) 32 else case$connections
  processx::run("oha", oha(case, cookie, connections, c("-n", 300)))
  if (isTRUE(case$slow)) {
    slow <- processx::process$new(
      "oha",
      oha(list(path = "/slow"), "", 4, c("-z", paste0(seconds + 5, "s")))
    )
    on.exit(slow$kill())
    Sys.sleep(0.3)
  }
  amount <- c("-w", "-z", paste0(seconds, "s"))
  result <- processx::run("oha", oha(case, cookie, connections, amount))
  result <- yyjsonr::read_json_str(result$stdout)
  codes <- result$statusCodeDistribution
  c(
    requests_per_second = result$summary$requestsPerSec,
    p50_ms = result$latencyPercentiles$p50 * 1000,
    p99_ms = result$latencyPercentiles$p99 * 1000,
    failures = sum(unlist(codes[names(codes) != "200"])) +
      sum(unlist(result$errorDistribution))
  )
}

memory_mb <- function(server) {
  server$get_memory_info()[["rss"]] / 1024^2
}

start <- function(framework) {
  began <- Sys.time()
  server <- processx::process$new(
    file.path(R.home("bin"), "Rscript"),
    c(paste0(framework, ".R"), port, site),
    wd = "apps",
    stderr = "|",
    cleanup_tree = TRUE
  )
  repeat {
    ok <- tryCatch(fetch(cases$text)$status_code == 200, error = \(e) FALSE)
    if (ok) {
      break
    }
    if (!server$is_alive() || Sys.time() - began > 30) {
      stop(framework, " did not start:\n", server$read_all_error())
    }
    Sys.sleep(0.01)
  }
  list(
    process = server,
    startup_ms = as.numeric(Sys.time() - began, units = "secs") * 1000
  )
}

benchmark <- function(framework) {
  server <- start(framework)
  on.exit({
    server$process$kill_tree()
    server$process$wait()
  })
  values <- list(
    server = c(
      startup_ms = server$startup_ms,
      memory_start_mb = memory_mb(server$process)
    )
  )
  for (name in names(cases)) {
    if (name == "session" && framework %in% no_sessions) {
      next
    }
    cookie <- check(framework, name, cases[[name]])
    values[[name]] <- measure(cases[[name]], cookie)
  }
  values$server[["memory_end_mb"]] <- memory_mb(server$process)
  do.call(
    rbind,
    lapply(names(values), \(case) {
      data.frame(
        framework = framework,
        case = case,
        metric = names(values[[case]]),
        value = signif(unname(values[[case]]), 5)
      )
    })
  )
}

# Building prints compiler output to stderr, and the path to stdout.
source_dir <- processx::run(
  file.path(R.home("bin"), "Rscript"),
  "../build.R",
  stderr_callback = \(text, ...) cat(text, file = stderr())
)$stdout
Sys.setenv(DOORBELL_SOURCE = trimws(source_dir))

commit <- system2("git", c("rev-parse", "--short", "HEAD"), stdout = TRUE)
versions <- vapply(frameworks, \(x) as.character(packageVersion(x)), "")
versions[["doorbell"]] <- read.dcf(
  file.path(Sys.getenv("DOORBELL_SOURCE"), "DESCRIPTION"),
  "Version"
)[[1]]
machine <- if (Sys.info()[["sysname"]] == "Darwin") {
  system2("sysctl", c("-n", "machdep.cpu.brand_string"), stdout = TRUE)
} else {
  sub(
    ".*: ",
    "",
    grep("model name", readLines("/proc/cpuinfo"), value = TRUE)[1]
  )
}

results <- list()
for (round in seq_len(rounds)) {
  # A different framework goes first in each round.
  order <- (seq_along(frameworks) + round - 2) %% length(frameworks) + 1
  for (framework in frameworks[order]) {
    message("Round ", round, " of ", rounds, ": ", framework)
    result <- benchmark(framework)
    results[[length(results) + 1]] <- cbind(
      date = format(Sys.time(), "%Y-%m-%d %H:%M"),
      commit = commit,
      machine = machine,
      r = as.character(getRversion()),
      load = round(ps::ps_loadavg()[[1]], 1),
      round = round,
      version = versions[[framework]],
      result
    )
  }
}
write.csv(
  do.call(rbind, results),
  "results.csv",
  row.names = FALSE,
  quote = FALSE
)
source("tables.R")
