# Put the medians in results.csv into both READMEs, between their markers:
#   cd bench/compare && Rscript tables.R
results <- read.csv("results.csv", colClasses = c(commit = "character"))
frameworks <- unique(results$framework[results$round == 1])

labels <- c(
  text = "Text",
  json = "JSON, small list",
  data_frame = "JSON, `mtcars`",
  parameters = "Path and query parameters",
  post_json = "POST a JSON body",
  static_file = "Static file, 10 KB",
  session = "Page with a session",
  one_connection = "Text, 1 connection",
  beside_slow = "Text beside slow requests"
)

number <- \(x) formatC(x, format = "f", digits = 0, big.mark = ",")
ms <- \(x) formatC(x, format = "f", digits = if (max(x) < 10) 2 else 1)

get_values <- function(framework, case, metric) {
  rows <- results$framework == framework &
    results$case == case &
    results$metric == metric
  results$value[rows]
}

markdown <- function(
  rows,
  names,
  cell,
  columns = frameworks,
  corner = "Request"
) {
  headers <- sub("mask_httpuv", "doorbell::mask_httpuv()", columns)
  body <- vapply(
    seq_along(rows),
    function(i) {
      cells <- vapply(columns, \(f) cell(f, rows[[i]]), "")
      paste0("| ", paste(c(names[[i]], cells), collapse = " | "), " |")
    },
    ""
  )
  c(
    paste0("| ", paste(c(corner, headers), collapse = " | "), " |"),
    paste0("| :-- |", strrep(" --: |", length(columns))),
    body
  )
}

# Replace what is between the markers of a page.
write_results <- function(file, lines) {
  page <- readLines(file)
  start <- grep("<!-- results -->", page, fixed = TRUE)
  end <- grep("<!-- /results -->", page, fixed = TRUE)
  writeLines(
    c(page[seq_len(start)], "", lines, "", page[end:length(page)]),
    file
  )
}

versions <- unique(results[c("framework", "version")])
versions <- versions[versions$framework != "mask_httpuv", ]
failed <- results[results$metric == "failures" & results$value > 0, ]
failed <- unique(failed[c("framework", "case")])
one <- results[1, ]

lines <- c(
  sprintf(
    "%s rounds on %s, on an %s with R %s, doorbell at commit `%s`.",
    max(results$round),
    sub(" .*", "", one$date),
    one$machine,
    one$r,
    one$commit
  ),
  paste0(
    "Versions: ",
    paste(versions$framework, versions$version, collapse = ", "),
    "."
  ),
  "",
  "Requests per second, where more is better:",
  "",
  # The median, and half the range as a percentage of it.
  markdown(names(labels), labels, function(framework, case) {
    x <- get_values(framework, case, "requests_per_second")
    if (length(x) == 0) {
      return("")
    }
    spread <- diff(range(x)) / 2 / median(x) * 100
    paste0(number(median(x)), " ±", number(spread), "%")
  }),
  "",
  "Latency in milliseconds, median / 99th percentile:",
  "",
  markdown(names(labels), labels, function(framework, case) {
    p50 <- get_values(framework, case, "p50_ms")
    if (length(p50) == 0) {
      return("")
    }
    p99 <- get_values(framework, case, "p99_ms")
    paste(ms(median(p50)), "/", ms(median(p99)))
  }),
  "",
  "The R process:",
  "",
  markdown(
    c("startup_ms", "memory_start_mb", "memory_end_mb"),
    c("Startup, ms", "Memory at start, MB", "Memory after load, MB"),
    function(framework, metric) {
      number(median(get_values(framework, "server", metric)))
    },
    corner = ""
  ),
  if (nrow(failed) > 0) {
    c(
      "",
      paste0(
        "Some requests failed: ",
        paste(failed$framework, "in", failed$case, collapse = ", "),
        "."
      )
    )
  }
)

write_results("../README.md", lines)

# The README of the package has fewer columns and rows.
rows <- labels[setdiff(names(labels), c("session", "beside_slow"))]
write_results(
  "../../README.md",
  markdown(
    names(rows),
    rows,
    \(framework, case) {
      number(median(get_values(framework, case, "requests_per_second")))
    },
    c("httpuv", "doorbell", "mask_httpuv", "nanonext", "plumber2")
  )
)
