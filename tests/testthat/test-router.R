skip_if_not_installed("curl")

start_router <- function(app) {
  serve(app, port = 0, block = FALSE)
}

get <- function(s, path, ...) {
  fetch(local_url(path, s$getPort()), ...)
}

header <- function(r, name) {
  curl::parse_headers_list(r$headers)[[name]]
}

test_that("string, raw and http_response() bodies", {
  s <- start_router(
    router() |>
      route("GET", "/text", function(req) "hello") |>
      route("GET", "/raw", function(req) as.raw(1:3)) |>
      route("GET", "/full", function(req) {
        http_response("{}", status = 201L, type = "application/json")
      })
  )
  on.exit(s$stop())

  r <- get(s, "/text")
  expect_equal(r$status_code, 200)
  expect_identical(rawToChar(r$content), "hello")
  expect_match(header(r, "content-type"), "^text/plain")

  r <- get(s, "/raw")
  expect_identical(r$content, as.raw(1:3))
  expect_identical(header(r, "content-type"), "application/octet-stream")

  r <- get(s, "/full")
  expect_equal(r$status_code, 201)
  expect_identical(header(r, "content-type"), "application/json")
})

test_that("path parameters are decoded and passed to two-argument handlers", {
  s <- start_router(
    router() |>
      route("GET", "/users/{id}", function(req, params) params$id) |>
      route("GET", "/files/{*path}", function(req, params) params$path)
  )
  on.exit(s$stop())

  expect_identical(rawToChar(get(s, "/users/42")$content), "42")
  expect_identical(rawToChar(get(s, "/users/a%20b")$content), "a b")
  expect_identical(rawToChar(get(s, "/files/x/y/z.txt")$content), "x/y/z.txt")
})

test_that("404 and 405 are answered without R", {
  calls <- 0L
  s <- start_router(
    router() |>
      route("GET", "/thing", function(req) {
        calls <<- calls + 1L
        "ok"
      })
  )
  on.exit(s$stop())

  r <- get(s, "/nope")
  expect_equal(r$status_code, 404)

  h <- curl::new_handle(customrequest = "DELETE")
  r <- get(s, "/thing", handle = h)
  expect_equal(r$status_code, 405)
  expect_identical(header(r, "allow"), "GET")
  expect_identical(calls, 0L)
})

test_that("fixed responses never reach R", {
  calls <- 0L
  s <- start_router(
    router() |>
      route("GET", "/health", fixed_response("ok")) |>
      route_fallback(function(req) {
        calls <<- calls + 1L
        "fallback"
      })
  )
  on.exit(s$stop())

  r <- get(s, "/health")
  expect_equal(r$status_code, 200)
  expect_identical(rawToChar(r$content), "ok")
  expect_identical(calls, 0L)

  r <- get(s, "/anything/else")
  expect_identical(rawToChar(r$content), "fallback")
  expect_identical(calls, 1L)
})

test_that("HEAD uses the GET route", {
  s <- start_router(router() |> route("GET", "/", function(req) "hello"))
  on.exit(s$stop())
  r <- get(s, "/", handle = curl::new_handle(nobody = TRUE))
  expect_equal(r$status_code, 200)
  expect_length(r$content, 0)
})

test_that("handler errors become 500s and promises resolve", {
  s <- start_router(
    router() |>
      route("GET", "/boom", function(req) stop("kaboom")) |>
      route("GET", "/later", function(req) {
        promises::promise(function(resolve, reject) {
          later::later(function() resolve("resolved"), 0.05)
        })
      })
  )
  on.exit(s$stop())

  r <- get(s, "/boom")
  expect_equal(r$status_code, 500)
  expect_match(rawToChar(r$content), "kaboom")

  r <- get(s, "/later")
  expect_identical(rawToChar(r$content), "resolved")
})

test_that("the request object is available to handlers", {
  s <- start_router(
    router() |>
      route("POST", "/echo", function(req) {
        paste(req$method(), req$header("x-test"), rawToChar(req$body()))
      })
  )
  on.exit(s$stop())

  h <- curl::new_handle(postfields = "payload")
  curl::handle_setheaders(h, "X-Test" = "yes")
  r <- get(s, "/echo", handle = h)
  expect_identical(rawToChar(r$content), "POST yes payload")
})

test_that("static directories are served alongside routes", {
  s <- start_router(
    router() |>
      route_static("/static", test_path("apps/content")) |>
      route("GET", "/", function(req) "root")
  )
  on.exit(s$stop())

  r <- get(s, "/static/data.txt", gzip = FALSE)
  expect_equal(r$status_code, 200)
  expect_identical(rawToChar(get(s, "/")$content), "root")
})

test_that("invalid routes are rejected when serving", {
  expect_error(
    serve(
      router() |> route("GET", "/a/{x", function(req) "x"),
      port = 0,
      block = FALSE
    )
  )
})

test_that("request methods work from code defined outside doorbell", {
  # Handlers written by users live outside the package namespace, where
  # `req$...` only works if the S3 methods are registered.
  handler <- evalq(
    function(req) paste(req$method(), req$path()),
    new.env(parent = globalenv())
  )
  s <- serve(router() |> route("GET", "/who", handler), port = 0, block = FALSE)
  on.exit(s$stop())
  r <- fetch(local_url("/who", s$getPort()))
  expect_equal(r$status_code, 200)
  expect_identical(rawToChar(r$content), "GET /who")
})

test_that("bodies over doorbell.max_body_bytes get 413", {
  withr::local_options(doorbell.max_body_bytes = 1000)
  s <- serve(
    router() |>
      route("POST", "/up", function(req) as.character(req$body_length())),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())
  post <- function(n) {
    h <- curl::new_handle(postfields = strrep("x", n))
    fetch(local_url("/up", s$getPort()), handle = h)
  }
  ok <- post(500)
  expect_equal(ok$status_code, 200)
  expect_identical(rawToChar(ok$content), "500")
  expect_equal(post(5000)$status_code, 413)
})
