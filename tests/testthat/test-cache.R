skip_if_not_installed("curl")

cache_header <- function(r) {
  curl::parse_headers_list(r$headers)$`x-doorbell-cache`
}

test_that("cached routes call R once per URL until they expire", {
  calls <- 0L
  s <- serve(
    router() |>
      route(
        "GET",
        "/items/{id}",
        function(req, params) {
          calls <<- calls + 1L
          paste("item", params$id, calls)
        },
        cache = 0.5
      ),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())
  url <- function(path) local_url(path, s$getPort())

  r1 <- fetch(url("/items/1"))
  r2 <- fetch(url("/items/1"))
  expect_identical(rawToChar(r1$content), "item 1 1")
  expect_identical(rawToChar(r2$content), "item 1 1")
  expect_identical(cache_header(r1), "MISS")
  expect_identical(cache_header(r2), "HIT")
  expect_identical(calls, 1L)

  # A different path or query string is a different entry.
  expect_identical(rawToChar(fetch(url("/items/2"))$content), "item 2 2")
  expect_identical(rawToChar(fetch(url("/items/1?x=1"))$content), "item 1 3")
  expect_identical(calls, 3L)

  Sys.sleep(0.6)
  r3 <- fetch(url("/items/1"))
  expect_identical(cache_header(r3), "MISS")
  expect_identical(calls, 4L)
})

test_that("errors and non-GET requests are not cached", {
  calls <- 0L
  s <- serve(
    router() |>
      route(
        "GET",
        "/fail",
        function(req) {
          calls <<- calls + 1L
          http_response("nope", status = 503L)
        },
        cache = 60
      ) |>
      route(
        "POST",
        "/post",
        function(req) {
          calls <<- calls + 1L
          "posted"
        },
        cache = 60
      ),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())

  expect_equal(fetch(local_url("/fail", s$getPort()))$status_code, 503)
  expect_equal(fetch(local_url("/fail", s$getPort()))$status_code, 503)
  expect_identical(calls, 2L)

  post <- function() curl::new_handle(postfields = "x")
  fetch(local_url("/post", s$getPort()), handle = post())
  fetch(local_url("/post", s$getPort()), handle = post())
  expect_identical(calls, 4L)
})

test_that("concurrent misses for one URL run the handler once", {
  calls <- 0L
  s <- serve(
    router() |>
      route(
        "GET",
        "/slow",
        function(req) {
          calls <<- calls + 1L
          promises::promise(function(resolve, reject) {
            later::later(function() resolve("done"), 0.2)
          })
        },
        cache = 60
      ),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())

  pool <- curl::new_pool()
  requests <- lapply(1:5, function(i) {
    curl_fetch_async(local_url("/slow", s$getPort()), pool = pool)
  })
  results <- extract(promises::promise_all(.list = requests))
  bodies <- vapply(results, function(r) rawToChar(r$content), "")
  expect_identical(bodies, rep("done", 5))
  expect_identical(calls, 1L)
})

test_that("cache must be a positive number for function handlers", {
  r <- router()
  expect_error(route(r, "GET", "/", function(req) "x", cache = 0), "positive")
  expect_error(route(r, "GET", "/", function(req) "x", cache = "1"), "positive")
  expect_error(route(r, "GET", "/", fixed_response("x"), cache = 5), "function")
})

test_that("cache hits and fixed responses serve a precompressed body to gzip clients", {
  big <- strrep("doorbell ", 2000)
  s <- serve(
    router() |>
      route("GET", "/cached", function(req) big, cache = 60) |>
      route("GET", "/fixed", fixed_response(big)),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())
  encoding <- function(r) curl::parse_headers_list(r$headers)$`content-encoding`

  for (path in c("/cached", "/fixed")) {
    url <- local_url(path, s$getPort())
    fetch(url)
    zipped <- fetch(url)
    plain <- fetch(url, gzip = FALSE)
    expect_identical(encoding(zipped), "gzip")
    expect_null(encoding(plain))
    expect_identical(rawToChar(zipped$content), big)
    expect_identical(rawToChar(plain$content), big)
  }
})
