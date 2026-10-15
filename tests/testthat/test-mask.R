skip_if_not_installed("curl")
skip_if_not_installed("fiery")
skip_if_not_installed("callr")

# fiery runs its own blocking event loop, so it gets its own process.
start_fiery <- function(port) {
  callr::r_bg(
    function(port) {
      httprs::mask_fiery()
      app <- fiery::Fire$new(host = "127.0.0.1", port = port)
      app$on("request", function(server, request, ...) {
        response <- request$respond()
        response$status <- 200L
        response$body <- paste("fiery on", request$path)
        response$type <- "text/plain"
      })
      app$ignite(block = TRUE, silent = TRUE)
    },
    args = list(port = port)
  )
}

test_that("fiery apps run on httprs with mask_fiery()", {
  port <- randomPort()
  proc <- start_fiery(port)
  on.exit(proc$kill())

  r <- NULL
  for (i in 1:100) {
    r <- tryCatch(
      curl::curl_fetch_memory(local_url("/hello", port)),
      error = function(e) NULL
    )
    if (!is.null(r)) break
    Sys.sleep(0.1)
  }
  expect_false(is.null(r))
  expect_equal(r$status_code, 200)
  expect_identical(rawToChar(r$content), "fiery on /hello")
})

test_that("mask_httpuv() rebinds fiery's imports and unmask_httpuv() restores them", {
  imports <- parent.env(asNamespace("fiery"))
  masked <- mask_httpuv("fiery")
  on.exit(unmask_httpuv("fiery"))
  expect_true(all(c("startServer", "service", "stopServer") %in% masked))
  expect_identical(get("startServer", envir = imports), httprs::startServer)
  unmask_httpuv("fiery")
  expect_identical(get("startServer", envir = imports), httpuv::startServer)
})
