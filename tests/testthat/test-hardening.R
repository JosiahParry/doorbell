skip_if_not_installed("curl")

test_that("static paths never leave their directory", {
  dir <- withr::local_tempdir()
  writeLines("public", file.path(dir, "a.txt"))
  secret <- withr::local_tempfile(lines = "secret")
  s <- local_app(router() |> route_static("/files", dir))
  root <- local_app(router() |> route_static("/", dir))

  expect_identical(ask(s, "/files/a.txt")$body, "public\n")
  expect_identical(ask(s, "/files//./a.txt")$body, "public\n")
  escapes <- c("/", "%2F", "//", "./", "../../../../../..", "%2e%2e/")
  for (escape in escapes) {
    path <- paste0("/files/", escape, sub("^/", "", secret))
    expect_identical(ask(s, path)$status, 404L, info = path)
    expect_identical(ask(root, sub("/files", "", path))$status, 404L)
  }
})

test_that("excluded static paths can't be respelled", {
  dir <- withr::local_tempdir()
  dir.create(file.path(dir, "private"))
  writeLines("secret", file.path(dir, "private", "a.txt"))
  server <- startServer(
    "127.0.0.1",
    0,
    list(
      call = \(req) list(status = 403L, body = "app"),
      staticPaths = list("/" = dir, "/private" = excludeStaticPath())
    )
  )
  withr::defer(server$stop())
  for (path in c("/private/a.txt", "//private/a.txt", "/./private//a.txt")) {
    expect_identical(ask(server, path)$status, 403L, info = path)
  }
})

test_that("a NUL byte in a request doesn't reach R", {
  s <- local_app(
    router() |>
      route_get("/u/{id}", \(id) id) |>
      route_get("/q", \(query) names(query)) |>
      route_get("/c", \(req) names(req$cookies())) |>
      route_post("/form", \(body) names(body))
  )
  expect_identical(ask(s, "/u/%00")$status, 400L)
  expect_identical(ask(s, "/q?a%00b=1")$status, 400L)
  expect_identical(ask(s, "/c", headers = c(cookie = "a=%00; b=1"))$body, "b")
  form <- c("content-type" = "application/x-www-form-urlencoded")
  expect_identical(ask(s, "/form", "POST", form, "a=%00")$status, 400L)
  expect_identical(ask(s, "/u/1")$body, "1")
})

test_that("events left over from a full batch still wake R", {
  n <- batch_size + 50L
  s <- local_app(router() |> route_get("/", "ok") |> route_get("/r", \() "r"))
  pool <- curl::new_pool(total_con = n, host_con = n)
  done <- 0
  for (i in seq_len(n)) {
    curl::curl_fetch_multi(
      local_url("/r", s$getPort()),
      done = \(r) done <<- done + 1,
      pool = pool
    )
  }
  # Let every request arrive while R is busy.
  end <- Sys.time() + 1
  while (Sys.time() < end) {
    curl::multi_run(timeout = 0.01, poll = TRUE, pool = pool)
  }
  run_until(\() {
    curl::multi_run(timeout = 0, poll = TRUE, pool = pool)
    done == n
  })
  expect_identical(done, as.numeric(n))
})

test_that("an interrupt doesn't stop the server", {
  s <- local_app(
    router() |>
      route_get("/interrupt", \() rlang::interrupt()) |>
      route_get("/", \() "ok")
  )
  status <- NULL
  curl::curl_fetch_multi(
    local_url("/interrupt", s$getPort()),
    done = \(r) status <<- r$status_code
  )
  run_until(\() {
    tryCatch(
      {
        curl::multi_run(timeout = 0, poll = TRUE)
        later::run_now(0.01)
      },
      interrupt = \(e) NULL
    )
    !is.null(status)
  })
  expect_identical(status, 503L)
  expect_identical(ask(s, "/")$body, "ok")
})

test_that("JSON responses don't end with a NUL", {
  s <- local_app(router() |> route_get("/", \() list(a = 1L)))
  expect_identical(ask(s, "/")$bytes, charToRaw("{\"a\":1}"))
})

test_that("HEAD requests and GET bodies don't fill the cache", {
  s <- local_app(
    router() |>
      route_get("/head", cache = 60, \(req) {
        if (req$method() == "HEAD") "" else "page"
      }) |>
      route_get("/body", cache = 60, \(body) paste("got", body))
  )
  ask(s, "/head", "HEAD")
  expect_identical(ask(s, "/head")$body, "page")
  text <- c("content-type" = "text/plain")
  expect_identical(ask(s, "/body", "GET", text, "evil")$body, "got evil")
  expect_identical(ask(s, "/body")$body, "got ")
})

test_that("event text can't add fields", {
  s <- local_app(
    router() |>
      route_get("/", \() {
        stream_events(\(stream) {
          stream$send("a\revent: admin\r\nb", id = 1)
          stream$comment("c\rdata: d")
          stream$close()
        })
      })
  )
  expect_identical(
    ask(s, "/")$body,
    "id: 1\ndata: a\ndata: event: admin\ndata: b\n\n: c\n: data: d\n\n"
  )
})

test_that("doorbell deletes an owned file after the client leaves", {
  file <- withr::local_tempfile(lines = "x")
  req <- list(status = 200L, body = list(file = file, owned = TRUE))
  s <- startServer(
    "127.0.0.1",
    0,
    list(call = \(r) {
      close(con)
      Sys.sleep(0.2)
      req
    })
  )
  withr::defer(s$stop())
  con <- socketConnection("127.0.0.1", s$getPort(), open = "r+b")
  writeBin(charToRaw("POST / HTTP/1.1\r\nhost: a\r\n\r\n"), con)
  expect_true(run_until(\() !file.exists(file)))
})

test_that("routes match encoded paths", {
  s <- local_app(
    router() |>
      route_get("/caf\u00e9", "cafe") |>
      route_get("/a b/{x}", \(x) x) |>
      route_get("/a-b", "dash")
  )
  expect_identical(ask(s, "/caf%C3%A9")$body, "cafe")
  expect_identical(ask(s, "/caf%c3%a9")$body, "cafe")
  expect_identical(ask(s, "/a%20b/c%2Fd")$body, "c/d")
  expect_identical(ask(s, "/a%2Db")$body, "dash")
})

test_that("a promise can reject with any value", {
  s <- local_app(
    router() |>
      route_get("/", \() promises::promise(\(resolve, reject) reject(42)))
  )
  expect_message(r <- ask(s, "/"), "42")
  expect_identical(r$status, 500L)
})

test_that("a header with a line break is an error", {
  s <- local_app(router() |> route_get("/", \() redirect("/x\r\ny: z")))
  expect_message(r <- ask(s, "/"), "line break")
  expect_identical(r$status, 500L)
})

test_that("respond_json() handles values that yyjsonr can't write", {
  body <- \(x) rawToChar(respond_json(x)$body)
  expect_identical(body(table(c("a", "a", "b"))), "[2,1]")
  expect_identical(body(list(x = array(1:3))), '{"x":[1,2,3]}')
  expect_identical(body(data.frame()), "[]")
  latin1 <- iconv("caf\u00e9", "UTF-8", "latin1")
  expect_identical(body(list(a = latin1)), body(list(a = "caf\u00e9")))
  expect_identical(
    body(data.frame(a = c(latin1, "b"))),
    body(data.frame(a = c("caf\u00e9", "b")))
  )
  expect_identical(
    body(data.frame(a = factor(latin1))),
    body(data.frame(a = factor("caf\u00e9")))
  )
  expect_identical(body(set_names(list(1L), latin1)), '{"caf\u00e9":1}')
})

test_that("latin1 text whose bytes are valid UTF-8 stays latin1", {
  x <- "\xc3\xa9"
  Encoding(x) <- "latin1"
  s <- local_app(router() |> route_get("/", \() x))
  expect_identical(ask(s, "/")$body, "\u00c3\u00a9")
  expect_identical(decodeURIComponent(x), "\u00c3\u00a9")
  expect_identical(rawToChar(respond_json(list(x))$body), '["\u00c3\u00a9"]')
})

test_that("Ctrl-C stops an idle server at once", {
  skip_on_os("windows")
  skip_if_not_installed("callr")
  p <- callr::r_bg(\() {
    doorbell::router() |>
      doorbell::route_get("/", "a") |>
      doorbell::serve(port = 0, block = TRUE)
  })
  withr::defer(p$kill())
  Sys.sleep(1.5)
  expect_true(p$is_alive())
  p$interrupt()
  p$wait(3000)
  expect_false(p$is_alive())
})

test_that("the cache separates every combination of Accept headers", {
  s <- local_app(
    router() |>
      route_get("/", \(req) req$header("accept") %||% "", cache = 60)
  )
  both <- list(accept = "*/*", accept = "application/json")
  expect_match(ask(s, "/", headers = both)$body, "application/json")
  expect_identical(ask(s, "/", headers = list(accept = "*/*"))$body, "*/*")
})

test_that("static paths handle odd requests and files", {
  dir <- withr::local_tempdir()
  writeLines("old", file.path(dir, "old.txt"))
  Sys.setFileTime(file.path(dir, "old.txt"), as.POSIXct("1960-01-01", "UTC"))
  s <- local_app(
    router() |>
      route_static("/", dir) |>
      route_get("/echo", \(body) paste("got", body))
  )
  expect_identical(ask(s, "/old.txt")$body, "old\n")
  range <- list(range = "bytes=0-1")
  expect_identical(ask(s, "/old.txt", headers = range)$body, "old\n")
  upgrade <- list(upgrade = "h2c", connection = "upgrade")
  expect_identical(ask(s, "/old.txt", headers = upgrade)$body, "old\n")
  text <- list("content-type" = "text/plain")
  r <- ask(s, "/echo", headers = text, body = "hi")
  expect_identical(r$body, "got hi")
})

test_that("another case doesn't get around an excluded path", {
  skip_on_os(c("linux", "solaris"))
  dir <- withr::local_tempdir()
  dir.create(file.path(dir, "private"))
  writeLines("secret", file.path(dir, "private", "s.txt"))
  s <- startServer(
    "127.0.0.1",
    0,
    list(
      call = \(req) list(status = 200L, headers = list(), body = "app"),
      staticPaths = list("/" = dir, "/private" = excludeStaticPath())
    )
  )
  withr::defer(s$stop())
  expect_identical(ask(s, "/private/s.txt")$body, "app")
  expect_identical(ask(s, "/PRIVATE/s.txt")$body, "app")
})

test_that("cache accepts any positive time", {
  n <- 0
  s <- local_app(
    router() |>
      route_get(
        "/a",
        \() {
          n <<- n + 1
          as.character(n)
        },
        cache = Inf
      ) |>
      route_get("/b", "b") |>
      route_get("/c", \() "c", cache = 1e12) |>
      allow_cors(max_age = Inf)
  )
  ask(s, "/a")
  expect_identical(ask(s, "/a")$body, "1")
  expect_snapshot(error = TRUE, {
    route(router(), c("GET", "POST"), "/", \() 1, cache = 60)
  })
})

test_that("a server doesn't replace a socket it can't connect to", {
  skip_on_os("windows")
  skip_if(Sys.info()[["user"]] == "root")
  path <- withr::local_tempfile(tmpdir = "/tmp")
  app <- list(call = \(req) list(status = 200L, headers = list(), body = "a"))
  s <- startPipeServer(path, -1, app)
  withr::defer(s$stop())
  Sys.chmod(path, "000")
  expect_error(startPipeServer(path, -1, app), "in use")
})

test_that("a server removes its socket after R changes directory", {
  skip_on_os("windows")
  dir <- withr::local_tempdir(tmpdir = "/tmp")
  app <- list(call = \(req) list(status = 200L, headers = list(), body = "a"))
  withr::with_dir(dir, s <- startPipeServer("sock", -1, app))
  expect_true(file.exists(file.path(dir, "sock")))
  s$stop()
  expect_true(run_until(\() !file.exists(file.path(dir, "sock"))))
})

test_that("respond_file() uses a Content-Type header", {
  file <- withr::local_tempfile(lines = "a", fileext = ".txt")
  type <- \(...) respond_file(file, ...)$headers
  expect_identical(
    type(headers = list("content-type" = "text/csv")),
    list(`Content-Type` = "text/csv")
  )
  expect_identical(
    type(headers = list("content-type" = "text/csv"), type = "a/b"),
    list(`Content-Type` = "a/b")
  )
})

test_that("middleware can add headers to an event stream", {
  s <- local_app(
    router() |>
      add_middleware(\(req, forward) forward() |> set_header("X-A", "1")) |>
      route_get("/", \() {
        stream_events(\(stream) {
          stream$send("hi")
          stream$close()
        })
      })
  )
  r <- ask(s, "/")
  expect_identical(r$body, "data: hi\n\n")
  expect_identical(r$headers[["x-a"]], "1")
  expect_identical(r$headers[["content-type"]], "text/event-stream")
})

test_that("doorbell checks arguments when you build the router", {
  expect_snapshot(error = TRUE, {
    route_error(router(), \(e) "a")
    add_middleware(router(), \() "a")
    allow_cors(router(), "https://example.com/")
    route_websocket(router(), "/", \(ws) NULL, origins = "example.com")
    serve(router() |> route("OPTIONS", "/", "a") |> allow_cors(), port = 0)
    set_cookie("a", "__Host-id", "1")
  })
  expect_snapshot({
    . <- route_get(router(), "/users/:id", "a")
    . <- route_get(router(), "/files/*", "a")
  })
  expect_no_error(route_error(router(), \(...) "a"))
})

test_that("an error in the error handler keeps the first error in the log", {
  s <- local_app(
    router() |>
      route_get("/", \() stop("first")) |>
      route_error(\(error, req) stop("second"))
  )
  log <- capture_messages(r <- ask(s, "/"))
  expect_match(paste(log, collapse = ""), "first.*second")
  expect_identical(r$status, 500L)
})

test_that("an invalid header name is an error", {
  s <- local_app(
    router() |> route_get("/", \() respond("a", headers = list("a b" = "c")))
  )
  expect_message(r <- ask(s, "/"), "invalid header name")
  expect_identical(r$status, 500L)
  dir <- withr::local_tempdir()
  expect_error(
    serve(route_static(router(), "/", dir, headers = c(a = "b\nc")), port = 0),
    "line break"
  )
})

test_that("a filename can end in a backslash", {
  form <- parse_multipart(
    charToRaw(
      "--b\r\nContent-Disposition: form-data; name=\"p\"; filename=\"a\\\"\r\n\r\nhey\r\n--b--\r\n"
    ),
    "multipart/form-data; boundary=b"
  )
  expect_identical(form[[1]]$filename, "a\\")
})

test_that("mask_shiny(cache_page) affects only Shiny", {
  skip_if_not_installed("shiny")
  withr::defer(unmask_httpuv("shiny"))
  mask_shiny(cache_page = 60)
  n <- 0
  s <- startServer(
    "127.0.0.1",
    0,
    list(call = \(req) {
      n <<- n + 1
      list(status = 200L, headers = list(), body = as.character(n))
    })
  )
  withr::defer(s$stop())
  expect_identical(c(ask(s, "/")$body, ask(s, "/")$body), c("1", "2"))
  imports <- parent.env(asNamespace("shiny"))
  expect_false(identical(imports$startServer, startServer))
  mask_shiny()
  expect_identical(imports$startServer, startServer)
})

test_that("deeply nested JSON gets a 400 response", {
  s <- local_app(router() |> route_post("/", \(body) class(body)))
  json <- list("content-type" = "application/json")
  send <- \(x) ask(s, "/", "POST", headers = json, body = x)$status
  nest <- \(n) paste0(strrep("[", n), strrep("]", n))
  expect_identical(send(nest(1e5)), 400L)
  expect_identical(send(nest(500)), 200L)
  expect_identical(send(paste0('["', strrep("[", 1000), '\\"[", 1]')), 200L)
})
