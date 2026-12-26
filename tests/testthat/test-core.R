test_that("an idle server leaves the later loop empty", {
  s <- startServer(
    "127.0.0.1",
    0,
    list(call = function(req) list(status = 200L))
  )
  on.exit(s$stop())
  expect_true(later::loop_empty())
})

test_that("a request round-trips through R", {
  s <- startServer(
    "127.0.0.1",
    0,
    list(
      call = function(req) {
        list(
          status = 200L,
          headers = list("X-Path" = req$PATH_INFO),
          body = "hi"
        )
      }
    )
  )
  on.exit(s$stop())
  r <- fetch(local_url("/abc?x=1", s$getPort()))
  expect_equal(r$status_code, 200)
  expect_identical(rawToChar(r$content), "hi")
  expect_identical(curl::parse_headers_list(r$headers)$`x-path`, "/abc")
})

test_that("apps with onHeaders receive the request body", {
  s <- startServer(
    "127.0.0.1",
    0,
    list(
      onHeaders = function(req) NULL,
      call = function(req) {
        list(status = 200L, body = rawToChar(req$rook.input$read()))
      }
    )
  )
  on.exit(s$stop())
  expect_identical(ask(s, "/", "POST", body = "payload")$body, "payload")
})

test_that("a client that leaves during the body leaves nothing behind", {
  s <- startServer(
    "127.0.0.1",
    0,
    list(
      onHeaders = function(req) NULL,
      call = function(req) list(status = 200L)
    )
  )
  on.exit(s$stop())
  con <- socketConnection("127.0.0.1", s$getPort(), open = "wb")
  writeLines(
    c("POST / HTTP/1.1", "Host: x", "Content-Length: 100", "", "part"),
    con,
    sep = "\r\n"
  )
  flush(con)
  pending <- \() length(getFromNamespace(".doorbell", "doorbell")$pending)
  expect_true(run_until(\() pending() == 1))
  close(con)
  expect_true(run_until(\() pending() == 0))
})

test_that("a character vector body keeps every element", {
  s <- startServer(
    "127.0.0.1",
    0,
    list(call = function(req) list(status = 200L, body = c("a", "b")))
  )
  on.exit(s$stop())
  expect_identical(ask(s, "/")$body, "a\nb")
})

test_that("latin1 text reaches the client as UTF-8", {
  text <- "caf\xe9"
  Encoding(text) <- "latin1"
  s <- local_app(router() |> route_get("/", \() text))
  body <- ask(s, "/")$body
  expect_identical(charToRaw(body), charToRaw(enc2utf8(text)))
})

test_that("an error in a later() callback doesn't stop serve()", {
  later::later(\() stop("callback failed"))
  later::later(\() interrupt(), 0.1)
  expect_message(service(0), "callback failed")
})
