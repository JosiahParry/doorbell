local_yml <- function(
  app,
  constructor = "app.R",
  options = NULL,
  env = parent.frame()
) {
  dir <- withr::local_tempdir(.local_envir = env)
  dir.create(file.path(dir, "www"))
  writeLines("file", file.path(dir, "www", "a.txt"))
  writeLines(app, file.path(dir, "app.R"))
  yml <- c("engine: doorbell", paste("constructor:", constructor), options)
  writeLines(yml, file.path(dir, "_server.yml"))
  file.path(dir, "_server.yml")
}

test_that("launch_server() runs an app in its folder, on the port it gets", {
  skip_if_not_installed("curl")
  skip_if_not_installed("yaml")
  opened <- NULL
  withr::local_options(browser = \(url) opened <<- url)
  folder <- getwd()
  app <- c(
    "app <- doorbell::router() |>",
    "  doorbell::route_get('/', 'hi') |>",
    "  doorbell::route_static('/files', 'www')"
  )
  # An app can end with a router or with serve().
  for (last in c("app", "doorbell::serve(app, port = 1, open = TRUE)")) {
    settings <- local_yml(c(app, last))
    port <- randomPort()
    url <- paste0("http://127.0.0.1:", port)
    later::later(\() {
      on.exit(interrupt())
      page <- curl::curl_fetch_memory(url)
      file <- curl::curl_fetch_memory(paste0(url, "/files/a.txt"))
      seen <<- rawToChar(c(page$content, file$content))
    })
    seen <- NULL
    expect_message(launch_server(settings, "127.0.0.1", port), url)
    expect_identical(seen, "hifile\n")
    expect_identical(getwd(), folder)
    expect_length(launch, 0)
  }
  expect_null(opened)
})

test_that("launch_server() explains a wrong _server.yml", {
  skip_if_not_installed("yaml")
  settings <- local_yml("1", constructor = "")
  expect_error(launch_server(settings), "needs a constructor")
  settings <- local_yml("1")
  expect_error(launch_server(settings), "must be a router")
  expect_length(launch, 0)
})

test_that("serve() prints its URL and opens it when asked", {
  opened <- NULL
  withr::local_options(browser = \(url) opened <<- c(opened, url))
  app <- router() |> route_get("/", "hi")
  expect_message(
    a <- serve(app, port = 0, block = FALSE, open = FALSE),
    "Serving on"
  )
  withr::defer(a$stop())
  expect_null(opened)
  b <- suppressMessages(serve(app, port = 0, block = FALSE, open = TRUE))
  withr::defer(b$stop())
  expect_identical(opened, b$url())
})

test_that("launch_server() uses the options in _server.yml", {
  skip_if_not_installed("yaml")
  app <- "doorbell::serve(doorbell::router(), host = \"0.0.0.0\", port = 1)"
  port <- randomPort()
  options <- c("options:", "  host: 127.0.0.1", paste("  port:", port))
  settings <- local_yml(app, options = options)
  later::later(interrupt)
  expect_message(launch_server(settings), paste0("127.0.0.1:", port))
  # What the platform asks for wins.
  other <- randomPort()
  later::later(interrupt)
  expect_message(launch_server(settings, port = other), paste0(":", other))
  settings <- local_yml(app, options = c("options:", "  port: abc"))
  expect_error(launch_server(settings), "`port` must be a whole number")
})
