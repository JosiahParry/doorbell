# These tests are time-sensitive, which makes CRAN unhappy.
skip_on_cran()
skip_if_not_installed("curl")
library(curl)

path_example_site <- function(...) {
  system.file("example-static-site", ..., package = "doorbell")
}

index_file_content <- raw_file_content(path_example_site("index.html"))
office_file_content <- raw_file_content(path_example_site("office.html"))

expect_example_site <- function(port, host = "127.0.0.1") {
  res <- fetch(local_url("/index.html", port), gzip = FALSE)
  expect_equal(res$status_code, 200)
  expect_identical(res$content, index_file_content)

  res <- fetch(local_url("/office.html", port), gzip = FALSE)
  expect_equal(res$status_code, 200)
  expect_identical(res$content, office_file_content)
}

start_example_server <- function(port) {
  r <- callr::r_bg(
    function(port) {
      ex <- system.file("example-static-site", package = "doorbell")
      doorbell::runStaticServer(
        ex,
        port = port,
        background = FALSE,
        browse = FALSE
      )
    },
    list(port = port)
  )

  max <- Sys.time() + 2
  while (length(r$read_error_lines()) == 0) {
    if (Sys.time() > max) {
      skip("Server didn't start up in 2 seconds")
    }
    Sys.sleep(0.1)
  }

  r
}

test_that("runStaticServer() in foreground with custom port", {
  port <- randomPort()

  r <- start_example_server(port)
  on.exit(
    {
      r$kill()
    },
    add = TRUE
  )

  expect_example_site(port)
})

test_that("runStaticServer() in foreground with default port", {
  skip_if_not(is_port_available(7446))

  r <- start_example_server(NULL)
  on.exit(
    {
      r$kill()
    },
    add = TRUE
  )

  expect_example_site(7446)
})

test_that("runStaticServer() throws an error for invalid ports", {
  on.exit({
    stopAllServers()
  }) # in case of a test failure

  expect_error(
    runStaticServer(path_example_site(), port = 0, background = TRUE)
  )
  expect_error(
    runStaticServer(path_example_site(), port = 700:720, background = TRUE)
  )
  expect_error(
    runStaticServer(path_example_site(), port = 74469, background = TRUE)
  )
  expect_error(
    runStaticServer(path_example_site(), port = "1234", background = TRUE)
  )
})

test_that("runStaticServer() throws an error if the requested port is used", {
  on.exit({
    stopAllServers()
  }) # in case of a test failure

  s1 <- runStaticServer(path_example_site(), background = TRUE, browse = FALSE)

  expect_error(
    runStaticServer(
      path_example_site(),
      port = s1$getPort(),
      background = TRUE,
      browse = FALSE
    )
  )
})

test_that("runStaticServer() in background uses default port", {
  skip_if_not(is_port_available(7446))

  s <- runStaticServer(path_example_site(), background = TRUE, browse = FALSE)
  on.exit(
    {
      stopServer(s)
    },
    add = TRUE
  )

  expect_example_site(7446)
})

test_that("runStaticServer() in background uses default port or random port", {
  skip_if_not(is_port_available(7446))

  s1 <- runStaticServer(path_example_site(), background = TRUE, browse = FALSE)
  on.exit(
    {
      s1$stop()
    },
    add = TRUE
  )

  s2 <- runStaticServer(path_example_site(), background = TRUE, browse = FALSE)
  on.exit(
    {
      s2$stop()
    },
    add = TRUE
  )

  expect_example_site(7446)
  expect_example_site(s2$getPort())
})

test_that("runStaticServer() in background errors if requested port is in use", {
  s1 <- runStaticServer(path_example_site(), background = TRUE, browse = FALSE)
  on.exit(
    {
      s1$stop()
    },
    add = TRUE
  )

  used_port <- s1$getPort()

  expect_error({
    s2 <- runStaticServer(
      path_example_site(),
      port = used_port,
      background = TRUE,
      browse = FALSE
    )
    s2$stop() # clean up in case test fails
  })
})

test_that("runStaticServer() prints informative console messages", {
  local_edition(3)

  expect_snapshot(
    {
      s <- runStaticServer(
        path_example_site(),
        background = TRUE,
        browse = FALSE
      )
      s$stop()
    },
    transform = function(x) {
      sub(path_example_site(), "/Users/user/path/to/site", x, fixed = TRUE)
    }
  )
})

test_that("a range request gets the whole file unless doorbell can answer it", {
  dir <- withr::local_tempdir()
  file <- file.path(dir, "a.txt")
  cat("0123456789", file = file)
  s <- local_app(router() |> route_static("/", dir))
  get <- \(...) ask(s, "/a.txt", headers = c(range = "bytes=0-3", ...))
  date <- get()$headers[["last-modified"]]

  expect_identical(get()$body, "0123")
  expect_identical(get("if-range" = date)$body, "0123")
  # The file changed since the client got its first part.
  old <- "Wed, 21 Oct 2015 07:28:00 GMT"
  expect_identical(get("if-range" = old)$body, "0123456789")
  expect_identical(get("if-range" = '"tag"')$status, 200L)

  for (range in c("lines=0-3", "bytes=0-1,3-4")) {
    r <- ask(s, "/a.txt", headers = c(range = range))
    expect_identical(r$status, 200L, info = range)
    expect_identical(r$body, "0123456789", info = range)
  }
})

test_that("route_static() says how long to keep a file", {
  dir <- withr::local_tempdir()
  cat("a", file = file.path(dir, "a.txt"))
  s <- local_app(
    router() |>
      route_static("/default", dir) |>
      route_static("/long", dir, max_age = 1e8) |>
      route_static("/zero", dir, max_age = 0) |>
      route_static("/none", dir, max_age = NULL) |>
      route_static("/other", dir, headers = c("X-A" = "b"), max_age = 60) |>
      route_static("/own", dir, headers = list("cache-control" = "no-cache"))
  )
  kept <- \(path) ask(s, paste0(path, "/a.txt"))$headers[["cache-control"]]
  expect_identical(kept("/default"), "public, max-age=86400")
  expect_identical(kept("/long"), "public, max-age=100000000")
  expect_identical(kept("/zero"), "public, max-age=0")
  expect_null(kept("/none"))
  expect_identical(kept("/other"), "public, max-age=60")
  expect_identical(ask(s, "/other/a.txt")$headers[["x-a"]], "b")
  expect_identical(kept("/own"), "no-cache")

  expect_snapshot(error = TRUE, {
    route_static(router(), "/", ".", max_age = -1)
    route_static(router(), "/", ".", max_age = "1 day")
  })
})

test_that("If-None-Match counts more than If-Modified-Since", {
  dir <- withr::local_tempdir()
  cat("a", file = file.path(dir, "a.txt"))
  writeBin(raw(2^20 + 1), file.path(dir, "big.bin"))
  s <- local_app(
    router() |>
      route_static("/", dir) |>
      route_static("/tag", dir, headers = c(ETag = '"v2"'))
  )
  status <- function(path, tag) {
    since <- "Thu, 01 Jan 2099 00:00:00 GMT"
    headers <- c("if-none-match" = tag, "if-modified-since" = since)
    ask(s, path, headers = headers)$status
  }
  for (file in c("/a.txt", "/big.bin")) {
    tagged <- paste0("/tag", file)
    expect_identical(status(file, '"v1"'), 200L, info = file)
    expect_identical(status(tagged, '"v1"'), 200L, info = file)
    expect_identical(status(tagged, 'W/"v1", "v2"'), 304L, info = file)
    expect_identical(status(file, "*"), 304L, info = file)
  }
})
