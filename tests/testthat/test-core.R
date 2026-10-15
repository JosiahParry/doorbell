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
