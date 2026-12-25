test_that("respond() sets the content type for its body", {
  expect_snapshot({
    respond("hi", 201L)
    respond(as.raw(1))
    respond()
    respond("a,b", headers = list("content-type" = "text/csv"))
    respond_json(list(a = 1, b = c("x", "y")), auto_unbox = FALSE)
    respond_html("<p>")
    redirect("/next", 303L)
  })
})

test_that("respond() and friends validate their input", {
  expect_snapshot(error = TRUE, {
    respond(list(1))
    respond("x", 42L)
    respond("x", headers = list("no name"))
    respond_file("no-such-file")
    redirect("/", 200L)
    abort_request(200L)
    set_cookie("x", "bad name", "1")
    set_cookie("x", "a", "1", path = "/; Secure")
    set_cookie("x", "a", "1", same_site = "None")
  })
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
        respond_file(path, download = "r\u00e9sum\u00e9.csv")
      }) |>
      route_get("/stream", \() {
        stream_response(type = "text/plain", \(stream) {
          stream$write("x")
          stream$close()
        }) |>
          set_header("X-Extra", "1")
      }) |>
      route_get("/accent", \() {
        respond("x", headers = list(`X-Name` = "caf\u00e9"))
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
    as_response(htmltools::p("a < b"))$body,
    "<p>a &lt; b</p>"
  )
  expect_match(
    as_response(htmltools::tagList("a", htmltools::br()))$headers[[1]],
    "text/html"
  )
})

test_that("respond() sends one Content-Type and rejects 1xx statuses", {
  x <- respond("x", headers = list(`content-type` = "a/b"), type = "text/html")
  expect_identical(x$headers, list(`Content-Type` = "text/html"))
  expect_error(respond(status = 101L), "status")
})
