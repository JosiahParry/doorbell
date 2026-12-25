skip_if_not_installed("curl")

test_that("handlers receive the arguments they name", {
  s <- local_app(
    router() |>
      route_get("/none", \() "none") |>
      route_get("/a/{x}/b/{y}", \(y, x) paste(x, y)) |>
      route_get("/q", \(query) paste(query$a, collapse = "+")) |>
      route_get("/all/{x}", \(req, params, query) {
        paste(req$method(), params$x, query$q)
      }) |>
      route_get("/default/{x}", \(x, n = 2, ...) paste(x, n))
  )
  expect_identical(ask(s, "/none")$body, "none")
  expect_identical(ask(s, "/a/1/b/2")$body, "1 2")
  expect_identical(ask(s, "/q?a=1&a=two+words&b=%26")$body, "1+two words")
  expect_identical(ask(s, "/all/7?q=z")$body, "GET 7 z")
  expect_identical(ask(s, "/default/k")$body, "k 2")
})

test_that("handlers can't name unknown arguments", {
  expect_snapshot(error = TRUE, {
    route_get(router(), "/users/{id}", \(user) user)
    route_get(router(), "/{body}", \(body) body)
    route_websocket(router(), "/", \(ws, body) body)
  })
})

test_that("body decodes by content type", {
  s <- local_app(
    router() |> route_post("/", \(body) list(body = body, class = class(body)))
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

test_that("route_error() replaces the default error response", {
  inner <- router() |>
    route_get("/a", \() stop("inner")) |>
    route_error(\(error, req) respond(conditionMessage(error), 502L))
  s <- local_app(
    router() |>
      mount("/in", inner) |>
      route_get("/b", \() stop("outer")) |>
      route_get("/c", \() abort_request(418L)) |>
      route_error(\(error, req) {
        if (req$path() == "/b") list(path = req$path()) else stop("again")
      })
  )
  expect_identical(ask(s, "/in/a")$status, 502L)
  expect_identical(ask(s, "/in/a")$body, "inner")
  expect_identical(ask(s, "/b")$body, '{"path":"/b"}')
  expect_identical(ask(s, "/c")$status, 418L)
})

test_that("middleware runs in order around every handler", {
  seen <- character()
  note <- function(name) {
    force(name)
    function(req, forward) {
      seen <<- c(seen, paste("in", name))
      response <- forward()
      seen <<- c(seen, paste("out", name))
      set_header(response, paste0("X-", name), "1")
    }
  }
  s <- local_app(
    router() |>
      add_middleware(note("a")) |>
      add_middleware(note("b")) |>
      route_get("/text", \() "text") |>
      route_get("/fixed", "fixed") |>
      route_get("/later", \() promises::promise_resolve("later")) |>
      route_get("/fail", \() stop("no"))
  )
  r <- ask(s, "/text")
  expect_identical(seen, c("in a", "in b", "out b", "out a"))
  expect_identical(r$headers[c("x-a", "x-b")], list(`x-a` = "1", `x-b` = "1"))
  expect_identical(ask(s, "/fixed")$headers$`x-a`, "1")
  r <- ask(s, "/later")
  expect_identical(r$body, "later")
  expect_identical(r$headers$`x-b`, "1")
  expect_message(r <- ask(s, "/fail"), "no")
  expect_identical(r$status, 500L)
  expect_identical(r$headers$`x-a`, "1")
})

test_that("middleware can skip the handler", {
  calls <- 0
  private <- router() |>
    add_middleware(\(req, forward) {
      if (is.null(req$header("authorization"))) {
        return(respond("no", 401L))
      }
      forward()
    }) |>
    route_get("/", \() {
      calls <<- calls + 1
      "secret"
    })
  s <- local_app(router() |> route_get("/", "open") |> mount("/x", private))
  expect_identical(ask(s, "/")$body, "open")
  expect_identical(ask(s, "/x")$status, 401L)
  expect_identical(calls, 0)
  r <- ask(s, "/x", headers = list(Authorization = "yes"))
  expect_identical(r$body, "secret")
})

test_that("a router refuses routes that skip its middleware", {
  guarded <- router() |> add_middleware(\(req, forward) forward())
  start <- \(app) serve(app, port = 0, block = FALSE)
  expect_snapshot(error = TRUE, {
    start(guarded |> route_get("/a", \() "a", cache = 5))
    start(guarded |> route_static("/files", tempdir()))
    start(guarded |> route_get("/news", event_channel()))
    start(guarded |> route_websocket("/ws", \(ws) NULL))
    mount(router(), "/x", guarded |> route_get("/a", \() "a", cache = 5))
    start(mount(
      guarded,
      "/x",
      router() |> route_static("/files", tempdir())
    ))
  })
})

test_that("body decodes a form with files", {
  s <- local_app(
    router() |>
      route_post("/", \(body) {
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
  s <- local_app(router() |> route_post("/", \(body) names(body)))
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
