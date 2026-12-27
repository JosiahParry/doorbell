skip_if_not_installed("curl")

test_that("handlers receive the arguments they name", {
  s <- local_app(
    router() |>
      route_get("/none", \() "none") |>
      route_get("/a/{x}/b/{y}", \(req) paste(req$params$x, req$params$y)) |>
      route_get("/q", \(req) paste(req$query$a, collapse = "+")) |>
      route_get("/all/{x}", \(state, req) {
        paste(req$method(), state$x, req$query_string())
      }) |>
      route_get("/default/{x}", \(req, n = 2, ...) paste(req$params$x, n)) |>
      add_state(x = 7)
  )
  expect_identical(ask(s, "/none")$body, "none")
  expect_identical(ask(s, "/a/1/b/2")$body, "1 2")
  expect_identical(ask(s, "/q?a=1&a=two+words&b=%26")$body, "1+two words")
  # Only the first question mark starts the query.
  expect_identical(ask(s, "/q??a=1&a=2")$body, "2")
  expect_identical(ask(s, "/all/7?q=z")$body, "GET 7 ?q=z")
  expect_identical(ask(s, "/default/k")$body, "k 2")
})

test_that("handlers can't name unknown arguments", {
  start <- \(app) serve(app, port = 0, block = FALSE)
  expect_snapshot(error = TRUE, {
    start(router() |> route_get("/users/{id}", \(user) user))
    start(router() |> route_get("/users/{id}", \(id) id))
    start(router() |> route_websocket("/", \(ws, body) body))
    start(router() |> add_state(db = 1) |> route_get("/", \(db) db))
    start(router() |> route_get("/", \() 1, layers = list(\(who) who)))
    start(router() |> route_get("/", \(error) 1))
  })
})

test_that("body decodes by content type", {
  s <- local_app(
    router() |>
      route_post("/", \(req) list(body = req$body, class = class(req$body)))
  )
  post <- function(body, type) {
    r <- ask(s, "/", "POST", list(`Content-Type` = type), body)
    if (r$status != 200) r else yyjsonr::read_json_str(r$body)
  }
  expect_identical(
    post('{"a":[1,2]}', "application/json; charset=utf-8")$body,
    list(a = 1:2)
  )
  expect_identical(post("[1]", "application/problem+json")$body, 1L)
  expect_identical(
    post("a=1&b=x+y&b=%C3%A9", "application/x-www-form-urlencoded")$body,
    list(a = "1", b = c("x y", "\u00e9"))
  )
  expect_identical(post("caf\u00e9", "text/plain")$body, "caf\u00e9")
  expect_identical(post("abc", "application/octet-stream")$class, "raw")
  expect_identical(post("{oops", "application/json")$status, 400L)
  expect_identical(post(as.raw(0xff), "text/plain")$status, 400L)
})

test_that("return values become responses", {
  s <- local_app(
    router() |>
      route_get("/null", \() NULL) |>
      route_get("/df", \() data.frame(a = 1:2)) |>
      route_get("/list", \() list(ok = TRUE)) |>
      route_get("/number", \() 3L) |>
      route_get("/lines", \() c("a", "b")) |>
      route_get("/html", \() {
        structure("<b>x</b>", html = TRUE, class = "html")
      }) |>
      route_get("/promise", \() promises::promise_resolve(list(ok = TRUE))) |>
      route_get("/function", \() mean)
  )
  expect_identical(ask(s, "/null")$status, 204L)
  expect_identical(ask(s, "/df")$body, '[{"a":1},{"a":2}]')
  expect_identical(ask(s, "/list")$body, '{"ok":true}')
  expect_identical(ask(s, "/number")$body, "3")
  expect_identical(ask(s, "/lines")$body, "a\nb")
  expect_match(ask(s, "/html")$headers$`content-type`, "^text/html")
  expect_identical(ask(s, "/promise")$body, '{"ok":true}')
  expect_message(r <- ask(s, "/function"), "Can't convert")
  expect_identical(r$status, 500L)
})

test_that("errors hide their message and abort_request() sends its own", {
  s <- local_app(
    router() |>
      route_get("/stop", \() stop("password is hunter2")) |>
      route_get("/abort", \() abort_request(404L, list(error = "gone"))) |>
      route_get("/plain", \() abort_request(403L)) |>
      route_get("/reject", \() promises::promise_reject("later")) |>
      route_get("/abort-later", \() {
        promises::promise_resolve(1) |>
          promises::then(\(x) abort_request(409L))
      }) |>
      route_get("/ok", \() "ok")
  )
  expect_message(r <- ask(s, "/stop"), "hunter2")
  expect_identical(r$status, 500L)
  expect_identical(r$body, "500 Internal Server Error\n")
  r <- ask(s, "/abort")
  expect_identical(r$status, 404L)
  expect_identical(r$body, '{"error":"gone"}')
  expect_identical(ask(s, "/plain")$body, "403 Forbidden\n")
  expect_message(r <- ask(s, "/reject"), "later")
  expect_identical(r$status, 500L)
  expect_identical(ask(s, "/abort-later")$status, 409L)
  expect_identical(ask(s, "/ok")$body, "ok")
})

test_that("body decodes a form with files", {
  s <- local_app(
    router() |>
      route_post("/", \(req) {
        body <- req$body
        c(
          names(body),
          body$note,
          body$photo$name,
          body$photo$type,
          length(body$photo$content),
          length(body$many)
        )
      })
  )
  file <- withr::local_tempfile(fileext = ".bin")
  writeBin(as.raw(c(0, 13, 10, 45, 45, 1)), file)
  handle <- curl::new_handle()
  curl::handle_setform(
    handle,
    note = "caf\u00e9",
    note = "two",
    photo = curl::form_file(file, "image/png", "a \"b\".png"),
    many = curl::form_file(file),
    many = curl::form_file(file)
  )
  r <- fetch(local_url("/", s$getPort()), handle = handle)
  text <- rawToChar(r$content)
  Encoding(text) <- "UTF-8"
  expect_identical(
    strsplit(text, "\n")[[1]],
    c(
      "note",
      "photo",
      "many",
      "caf\u00e9",
      "two",
      "a \"b\".png",
      "image/png",
      "6",
      "2"
    )
  )
})

test_that("body rejects a broken multipart form", {
  s <- local_app(router() |> route_post("/", \(req) names(req$body)))
  send <- function(body, type = "multipart/form-data; boundary=x") {
    ask(s, "/", "POST", c("content-type" = type), body)$status
  }
  part <- "content-disposition: form-data; name=\"a\"\r\n\r\n1\r\n"
  expect_identical(send(paste0("--x\r\n", part, "--x--\r\n")), 200L)
  expect_identical(send(paste0("--x\r\n", part)), 400L)
  expect_identical(send(paste0("--y\r\n", part, "--y--\r\n")), 400L)
  expect_identical(send("--x\r\n\r\n1\r\n--x--"), 400L)
  expect_identical(send("--x--", "multipart/form-data"), 400L)
})

test_that("an object that JSON can't hold gets a clear error", {
  expect_snapshot(error = TRUE, {
    write_json(list(a = 1, b = quote(x + y)))
    write_json(structure(list(mean), class = "model"))
    write_json(1i)
    write_json(list(new.env()))
  })
  time <- as.POSIXlt("2024-01-02 03:04:05", tz = "UTC")
  expect_identical(
    write_json(list(time)),
    write_json(list(as.POSIXct(time)))
  )
})

test_that("the log says where an error happened", {
  find_user <- function(id) stop("No user ", id)
  s <- local_app(
    router() |>
      route_get("/users/{id}", \(req) find_user(req$params$id)) |>
      route_post("/", \() stop("Out of tea")) |>
      route_fallback(\() stop("Lost"))
  )
  expect_snapshot({
    . <- ask(s, "/users/7")
    . <- ask(s, "/", "POST")
    . <- ask(s, "/nope")
  })
})
