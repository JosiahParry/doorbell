test_that("response() chooses the content type for its body", {
  expect_snapshot({
    response("hi", 201L)
    response(as.raw(1))
    response()
    response(list(a = 1, b = c("x", "y")))
    response(I("a"))
    response("a,b", headers = list("content-type" = "text/csv"))
    response("<p>", content_type = "text/html")
    response("{}", content_type = "application/json")
    response(mtcars, content_type = "application/yaml")
    redirect("/next", 303L)
  })
})

test_that("response() and friends validate their input", {
  expect_snapshot(error = TRUE, {
    response(mean)
    response(response("a"))
    response(promises::promise_resolve(1))
    response("x", 42L)
    response("x", headers = list("no name"))
    response("x", content_type = 1)
    response_file("no-such-file")
    redirect("/", 200L)
    abort_request(200L)
    set_cookie("x", "bad name", "1")
    set_cookie("x", "a", "1", path = "/; Secure")
    set_cookie("x", "a", "1", same_site = "None")
  })
})

test_that("response() and a returned value send the same", {
  for (x in list("a", c("a", "b"), 1:3, list(a = 1), mtcars, factor("a"))) {
    expect_identical(response(x), as_response(x))
  }
  registerS3method(
    "as_response",
    "doorbell_test",
    \(x, ...) response(x$text, status = 202L, headers = list(a = "1")),
    envir = asNamespace("doorbell")
  )
  x <- structure(list(text = "hi"), class = "doorbell_test")
  expect_identical(response(x)$status, 202L)
  expect_identical(response(x, 201L, list(b = "2"))$status, 201L)
  expect_named(
    response(x, 201L, list(b = "2"))$headers,
    c("a", "Content-Type", "b"),
    ignore.order = TRUE
  )
})

test_that("headers and cookies pipe onto any response", {
  r <- list(a = 1) |>
    set_header("x-one", "1") |>
    set_header("X-One", "2") |>
    set_cookie("id", "a b;c", max_age = 1e6, secure = TRUE) |>
    set_cookie("b", "2", http_only = FALSE, same_site = "Strict")
  expect_identical(r$headers$`X-One`, "2")
  expect_null(r$headers$`x-one`)
  expect_identical(
    unname(unlist(r$headers[names(r$headers) == "Set-Cookie"])),
    c(
      paste(
        "id=a%20b%3Bc; Max-Age=1000000; Path=/; Secure;",
        "HttpOnly; SameSite=Lax"
      ),
      "b=2; Path=/; SameSite=Strict"
    )
  )
  expect_match(delete_cookie("x", "id")$headers$`Set-Cookie`, "^id=; Max-Age=0")
})

test_that("cookies, files and streams round-trip", {
  skip_if_not_installed("curl")
  path <- withr::local_tempfile(fileext = ".csv", lines = "a,b")
  s <- local_app(
    router() |>
      route_get("/set", \() set_cookie("x", "k", "v w")) |>
      route_get("/get", \(req) req$cookies()) |>
      route_get("/file", \() {
        response_file(path, download = "r\u00e9sum\u00e9.csv")
      }) |>
      route_get("/stream", \() {
        stream_response(content_type = "text/plain", \(stream) {
          stream$write("x")
          stream$close()
        }) |>
          set_header("X-Extra", "1")
      }) |>
      route_get("/accent", \() {
        response("x", headers = list(`X-Name` = "caf\u00e9"))
      })
  )
  expect_match(ask(s, "/set")$headers$`set-cookie`, "^k=v%20w; ")
  expect_identical(
    ask(s, "/get", headers = list(Cookie = "k=v%20w; z=\"q\""))$body,
    '{"k":"v w","z":"q"}'
  )
  r <- ask(s, "/file")
  expect_identical(r$headers$`content-type`, "text/csv; charset=UTF-8")
  expect_match(r$headers$`content-disposition`, "r%C3%A9sum%C3%A9.csv")
  expect_match(r$body, "^a,b")
  expect_identical(ask(s, "/stream")$headers$`x-extra`, "1")
  expect_length(ask(s, "/accent")$headers$`x-name`, 1)
})

test_that("as_response() has methods for other classes", {
  skip_if_not_installed("htmltools")
  expect_identical(
    encode_response(as_response(htmltools::p("a < b")))$body,
    "<p>a &lt; b</p>"
  )
  expect_match(
    as_response(htmltools::tagList("a", htmltools::br()))$headers[[1]],
    "text/html"
  )
})


test_that("response() sends one Content-Type and rejects 1xx statuses", {
  x <- response(
    "x",
    headers = list(`content-type` = "a/b"),
    content_type = "a/c"
  )
  expect_identical(x$headers, list(`Content-Type` = "a/c"))
  expect_error(response(status = 101L), "status")
})

test_that("redirect() writes a URL in ASCII", {
  to <- \(url) redirect(url)$headers$Location
  expect_identical(to("/caf\u00e9 x?a=%20#b"), "/caf%C3%A9%20x?a=%20#b")
  expect_identical(to(iconv("/caf\u00e9", "UTF-8", "latin1")), "/caf%C3%A9")
  expect_identical(
    to("https://example.com/a?b=c&d"),
    "https://example.com/a?b=c&d"
  )
})
