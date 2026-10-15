skip_if_not_installed("curl")
skip_if_not_installed("plumber2")
skip_if_not_installed("callr")

start_plumber2 <- function(port, file) {
  callr::r_bg(
    function(port, file) {
      library(httprs)
      httprs::mask_plumber2()
      plumber2::api(file) |>
        plumber2::api_get(
          "/echo",
          httprs::sse_handler(function(stream, query) {
            stream$send(query$x)
            stream$close()
          })
        ) |>
        plumber2::api_run(
          port = port,
          block = TRUE,
          showcase = FALSE,
          silent = TRUE
        )
    },
    args = list(port = port, file = file)
  )
}

wait_for <- function(url, tries = 150) {
  for (i in seq_len(tries)) {
    r <- tryCatch(curl::curl_fetch_memory(url), error = function(e) NULL)
    if (!is.null(r)) {
      return(r)
    }
    Sys.sleep(0.1)
  }
  NULL
}

test_that("plumber2 runs on httprs and streams server-sent events", {
  port <- randomPort()
  proc <- start_plumber2(
    port,
    normalizePath(test_path("apps/plumber2/api.R"))
  )
  on.exit(proc$kill())

  r <- wait_for(local_url("/hello", port))
  if (is.null(r)) {
    fail(paste(proc$read_all_error(), collapse = "\n"))
  }
  expect_equal(r$status_code, 200)
  expect_match(rawToChar(r$content), "hello")

  # The @sse annotation.
  r <- curl::curl_fetch_memory(local_url("/ticks", port))
  expect_equal(r$status_code, 200)
  expect_identical(
    rawToChar(r$content),
    "event: tick\ndata: one\n\nevent: tick\ndata: two\n\n"
  )
  headers <- curl::parse_headers_list(r$headers)
  expect_identical(headers$`content-type`, "text/event-stream")

  # sse_handler() with plumber2 handler arguments.
  r <- curl::curl_fetch_memory(local_url("/echo?x=hi", port))
  expect_identical(rawToChar(r$content), "data: hi\n\n")
})
