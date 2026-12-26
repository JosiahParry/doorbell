skip_if_not_installed("curl")

# "a|b" to c("a", "b") and back.
read_bars <- \(bytes) strsplit(rawToChar(bytes), "|", fixed = TRUE)[[1]]
write_bars <- \(x) paste(unlist(x), collapse = "|")

test_that("a registered type reads and writes bodies", {
  s <- local_app(
    router() |>
      register_content_type(c("a/bars", "A/Pipes"), write_bars, read_bars) |>
      route_post("/", \(req) as.list(req$body)) |>
      route_get("/", \() response(list("x", 2), content_type = "a/bars")) |>
      route_get("/fixed", response(list(1, 2), content_type = "a/pipes")) |>
      route_get("/text", \() response("as|is", content_type = "a/bars")) |>
      route_get("/json", \() list(1L))
  )
  send <- \(type) ask(s, "/", "POST", c("content-type" = type), "a|b")
  expect_identical(send("a/bars; charset=utf-8")$body, '["a","b"]')
  expect_identical(send("a/PIPES")$body, '["a","b"]')
  r <- ask(s, "/")
  expect_identical(r$body, "x|2")
  expect_identical(r$headers$`content-type`, "a/bars")
  expect_identical(ask(s, "/fixed")$body, "1|2")
  expect_identical(ask(s, "/text")$body, "as|is")
  expect_identical(ask(s, "/json")$body, "[1]")
})

test_that("a registered type comes before the built-in ones", {
  s <- local_app(
    router() |>
      register_content_type(
        "application/json",
        serialize = \(x) charToRaw("mine"),
        deserialize = \(bytes) length(bytes)
      ) |>
      register_content_type("text/html", \(x) "my html") |>
      route_post("/", \(req) response(paste(req$body))) |>
      route_get("/", \() list(1)) |>
      route_get("/html", \() htmltools::p("x"))
  )
  json <- c("content-type" = "application/json")
  expect_identical(ask(s, "/", "POST", json, "{}")$body, "2")
  expect_identical(ask(s, "/")$body, "mine")
  expect_identical(ask(s, "/html")$body, "my html")
})

test_that("one of the two functions is enough", {
  inner <- router() |>
    register_content_type("a/bars", deserialize = read_bars) |>
    route_post("/", \(req) response(as.list(req$body), content_type = "a/bars"))
  s <- local_app(
    router() |>
      register_content_type("a/bars", write_bars) |>
      nest_router("/both", inner) |>
      route_post("/", \(req) class(req$body)) |>
      route_get("/none", \() response(1, content_type = "a/other"))
  )
  bars <- c("content-type" = "a/bars")
  expect_identical(ask(s, "/both", "POST", bars, "a|b")$body, "a|b")
  expect_identical(ask(s, "/", "POST", bars, "a|b")$body, "raw")
  expect_message(r <- ask(s, "/none"), "register_content_type")
  expect_identical(r$status, 500L)
})

test_that("a body that a deserializer can't read gives a 400", {
  s <- local_app(
    router() |>
      register_content_type("a/bad", deserialize = \(bytes) stop("oops")) |>
      register_content_type("a/abort", deserialize = \(bytes) {
        abort_request(415L)
      }) |>
      register_content_type("a/wrong", serialize = \(x) 1) |>
      route_post("/", \(req) req$body) |>
      route_get("/", \() response(1, content_type = "a/wrong"))
  )
  send <- \(type) ask(s, "/", "POST", c("content-type" = type), "x")
  expect_message(r <- send("a/bad"), "oops")
  expect_identical(r$status, 400L)
  expect_identical(r$body, "The body is not valid a/bad\n")
  expect_identical(send("a/abort")$status, 415L)
  expect_message(r <- ask(s, "/"), "must return text")
  expect_identical(r$status, 500L)
  expect_identical(
    ask(s, "/", "POST", c("content-type" = "a/bad"))$status,
    204L
  )
})

test_that("register_content_type() reports mistakes", {
  expect_snapshot(error = TRUE, {
    register_content_type(router(), "a/b")
    register_content_type(router(), "yaml", serialize = identity)
    register_content_type(router(), character(), serialize = identity)
    register_content_type(router(), "a/b", serialize = "x")
  })
})

test_that("JSON ends without the NUL byte from yyjsonr", {
  expect_equal(write_json(1:2), charToRaw("[1,2]"))
  json <- charToRaw("[1,2]")
  expect_equal(drop_nul(json), json)
})
