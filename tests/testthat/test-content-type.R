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

test_that("a route can set the content type of its values", {
  bytes <- as.raw(1:3)
  s <- local_app(
    router() |>
      register_content_type("a/bars", write_bars) |>
      route_get("/arms", content_type = "a/bars", \(req) {
        switch(
          req$query$arm,
          early = return(list(1, 2)),
          text = "as|is",
          bytes = bytes,
          json = response(list(1L), status = 201L),
          redirect = redirect("/"),
          nothing = NULL,
          later = promises::promise_resolve(list(3, 4)),
          later_json = promises::promise_resolve(response(list(1L))),
          abort = abort_request(404L, "No such arm"),
          stream = stream_response(content_type = "a/b", \(stream) {
            stream$close()
          })
        )
      }) |>
      route_get("/html", \() "<p>", content_type = "text/html") |>
      route_get("/tags", \() htmltools::p("x"), content_type = "text/html") |>
      route_get("/named", \() c(a = "x"), content_type = "application/json") |>
      route_get("/fixed", list(1, 2), content_type = "a/bars") |>
      route_get(
        "/cached",
        \() list(1, 2),
        cache = 60,
        content_type = "a/bars"
      ) |>
      route_get(
        "/layers",
        \() list(1, 2),
        layers = list(\(req) if (!is.null(req$query$stop)) response("stop")),
        content_type = "a/bars"
      ) |>
      route("PUT", "/any", \() list(1, 2), content_type = "a/bars") |>
      route_post("/any", \() list(1, 2), content_type = "a/bars") |>
      route_patch("/any", \() list(1, 2), content_type = "a/bars") |>
      route_delete("/any", \() list(1, 2), content_type = "a/bars") |>
      route_put("/put", \() list(1, 2), content_type = "a/bars")
  )
  expect_sent <- function(r, body, type, status = 200L) {
    expect_identical(r$body, body)
    expect_identical(r$headers$`content-type`, type)
    expect_identical(r$status, status)
  }
  arm <- \(x) ask(s, paste0("/arms?arm=", x))
  expect_sent(arm("early"), "1|2", "a/bars")
  expect_sent(arm("text"), "as|is", "a/bars")
  expect_sent(arm("bytes"), rawToChar(bytes), "a/bars")
  expect_sent(arm("json"), "[1]", "application/json", 201L)
  expect_sent(arm("later"), "3|4", "a/bars")
  expect_sent(arm("later_json"), "[1]", "application/json")
  expect_sent(arm("abort"), "No such arm", "text/plain; charset=UTF-8", 404L)
  expect_identical(arm("redirect")$status, 302L)
  expect_identical(arm("nothing")$status, 204L)
  expect_identical(arm("stream")$headers$`content-type`, "a/b")

  html <- "text/html; charset=UTF-8"
  expect_sent(ask(s, "/html"), "<p>", html)
  expect_sent(ask(s, "/tags"), "<p>x</p>", html)
  expect_sent(ask(s, "/named"), '"x"', "application/json")
  expect_sent(ask(s, "/fixed"), "1|2", "a/bars")
  expect_sent(ask(s, "/cached"), "1|2", "a/bars")
  expect_sent(ask(s, "/cached"), "1|2", "a/bars")
  expect_sent(ask(s, "/layers"), "1|2", "a/bars")
  expect_sent(ask(s, "/layers?stop=1"), "stop", "text/plain; charset=UTF-8")
  for (method in c("PUT", "POST", "PATCH", "DELETE")) {
    expect_sent(ask(s, "/any", method), "1|2", "a/bars")
  }
  expect_sent(ask(s, "/put", "PUT"), "1|2", "a/bars")
})

test_that("a nested route keeps its content type and uses the outer serializer", {
  inner <- router() |>
    route_get("/typed", \() list(1, 2), content_type = "a/bars") |>
    route_get("/plain", \() list(1L))
  s <- local_app(
    router() |>
      register_content_type("a/bars", write_bars) |>
      nest_router("/in", inner)
  )
  expect_identical(ask(s, "/in/typed")$body, "1|2")
  expect_identical(ask(s, "/in/plain")$body, "[1]")
})

test_that("mistakes in the content type of a route are errors", {
  expect_snapshot(error = TRUE, {
    route_get(router(), "/", \() 1, content_type = 1)
    route_get(router(), "/", event_channel(), content_type = "text/csv")
  })
  s <- local_app(
    router() |> route_get("/", \() list(1), content_type = "a/none")
  )
  expect_message(r <- ask(s, "/"), "register_content_type")
  expect_identical(r$status, 500L)
})
