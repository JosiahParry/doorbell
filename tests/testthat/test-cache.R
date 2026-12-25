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
          respond("nope", status = 503L)
        },
        cache = 60
      ) |>
      route(
        "POST",
        "/post",
        function(req) {
          calls <<- calls + 1L
          "posted"
        }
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
  expect_snapshot(error = TRUE, {
    route_get(r, "/", \() "x", cache = 0)
    route_get(r, "/", \() "x", cache = "1")
    route_get(r, "/", "x", cache = 5)
  })
})

test_that("cache hits and fixed responses serve a precompressed body to gzip clients", {
  big <- strrep("doorbell ", 2000)
  s <- serve(
    router() |>
      route("GET", "/cached", function(req) big, cache = 60) |>
      route("GET", "/fixed", big),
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

test_that("responses for one client are not cached", {
  calls <- 0L
  count <- function(response) {
    calls <<- calls + 1L
    response
  }
  s <- local_app(
    router() |>
      route_get("/cookie", \() count(set_cookie("x", "id", "1")), cache = 60) |>
      route_get(
        "/private",
        \() count(set_header("x", "Cache-Control", "private, max-age=5")),
        cache = 60
      ) |>
      route_get(
        "/vary",
        \() count(set_header("x", "Vary", "Cookie")),
        cache = 60
      ) |>
      route_get("/open", \() count("x"), cache = 60)
  )
  for (path in c("/cookie", "/private", "/vary")) {
    calls <- 0L
    ask(s, path)
    ask(s, path)
    expect_identical(calls, 2L)
  }
  calls <- 0L
  ask(s, "/open", headers = list(Authorization = "a"))
  ask(s, "/open", headers = list(Authorization = "b"))
  expect_identical(calls, 2L)
})

test_that("each Accept header has its own entry", {
  s <- local_app(
    router() |>
      route_get(
        "/",
        \(req) set_header(req$header("accept"), "Vary", "Accept"),
        cache = 60
      )
  )
  expect_identical(ask(s, "/", headers = list(Accept = "a/a"))$body, "a/a")
  expect_identical(ask(s, "/", headers = list(Accept = "b/b"))$body, "b/b")
  r <- ask(s, "/", headers = list(Accept = "a/a"))
  expect_identical(r$headers$`x-doorbell-cache`, "HIT")
})
