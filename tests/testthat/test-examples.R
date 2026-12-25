skip_if_not_installed("curl")

# Run an example up to its last line, which starts the server.
load_example <- function(name) {
  file <- system.file("examples", paste0(name, ".R"), package = "doorbell")
  code <- parse(file)
  env <- new.env(parent = globalenv())
  for (line in code[-length(code)]) {
    eval(line, env)
  }
  env$app
}

test_that("api.R adds, finishes and deletes tasks", {
  s <- local_app(load_example("api"))
  json <- c("content-type" = "application/json")
  added <- ask(s, "/tasks", "POST", json, "{\"title\":\"Tea\"}")
  expect_identical(added$status, 201L)
  expect_identical(added$headers$location, "/tasks/1")
  expect_match(ask(s, "/tasks/1", "PATCH")$body, "\"done\":true")
  expect_identical(ask(s, "/tasks?open=true")$body, "[]")
  expect_identical(ask(s, "/tasks/1", "DELETE")$status, 204L)
  expect_identical(ask(s, "/tasks/1")$status, 404L)
  expect_identical(ask(s, "/tasks", "POST", json, "{}")$status, 422L)
})

test_that("chat.R serves the page and accepts messages", {
  s <- local_app(load_example("chat"))
  expect_match(ask(s, "/")$body, "EventSource")
  form <- c("content-type" = "application/x-www-form-urlencoded")
  expect_identical(ask(s, "/messages", "POST", form, "text=hi")$status, 204L)
  expect_identical(ask(s, "/messages", "POST", form, "a=1")$status, 400L)
})

test_that("stream.R sends every row", {
  s <- local_app(load_example("stream"))
  rows <- strsplit(ask(s, "/rows")$body, "\n")[[1]]
  expect_length(rows, 1e5)
  expect_identical(rows[[1e5]], "{\"row\":100000}")
})

test_that("middleware.R checks the token", {
  s <- local_app(load_example("middleware"))
  expect_identical(ask(s, "/health")$body, "ok")
  suppressMessages({
    expect_identical(ask(s, "/admin/cars")$status, 401L)
    token <- c(authorization = "Bearer secret")
    expect_identical(ask(s, "/admin/cars", headers = token)$status, 200L)
  })
})

test_that("the other examples build their apps", {
  expect_output(print(load_example("websocket")), "/rooms/{room}", fixed = TRUE)
  skip_if_not_installed("plumber2")
  expect_s3_class(load_example("plumber2"), "Fire")
})
