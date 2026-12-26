skip_if_not_installed("curl")
skip_if_not_installed("websocket")

connect <- function(server, path) {
  client <- websocket::WebSocket$new(
    sub("^http", "ws", paste0(server$url(), path)),
    autoConnect = FALSE,
    errorLogChannels = "none"
  )
  got <- new.env()
  got$messages <- character()
  got$closed <- NULL
  client$onMessage(\(event) got$messages <- c(got$messages, event$data))
  client$onClose(\(event) got$closed <- event$code)
  client$connect()
  list(client = client, got = got)
}

test_that("route_websocket() passes named arguments and echoes", {
  closed <- 0
  s <- local_app(
    router() |>
      route_get("/rooms/{room}", \(req) paste("page", req$params$room)) |>
      route_websocket("/rooms/{room}", \(ws, req) {
        room <- req$params$room
        query <- req$query
        ws$send(paste(room, query$who))
        ws$onMessage(\(binary, message) ws$send(toupper(message)))
        ws$onClose(\() closed <<- closed + 1)
      }) |>
      route_websocket("/only", \(ws) NULL)
  )
  x <- connect(s, "/rooms/a%20b?who=me")
  run_until(\() length(x$got$messages) == 1)
  x$client$send("hi")
  run_until(\() length(x$got$messages) == 2)
  expect_identical(x$got$messages, c("a b me", "HI"))
  x$client$close()
  expect_true(run_until(\() closed == 1))

  expect_identical(ask(s, "/rooms/z")$body, "page z")
  expect_identical(ask(s, "/only")$status, 426L)
})

test_that("stopping the last server still runs onClose", {
  closed <- 0
  s <- local_app(
    router() |>
      route_websocket("/", \(ws) {
        ws$send("ready")
        ws$onClose(\() closed <<- closed + 1)
      })
  )
  x <- connect(s, "/")
  run_until(\() length(x$got$messages) == 1)
  s$stop()
  expect_true(run_until(\() closed == 1))
  expect_length(getFromNamespace(".doorbell", "doorbell")$ws, 0)
})

test_that("an error in the handler closes the connection", {
  s <- local_app(router() |> route_websocket("/", \(ws) stop("oops")))
  expect_message(
    {
      x <- connect(s, "/")
      run_until(\() !is.null(x$got$closed))
    },
    "oops"
  )
  expect_identical(x$got$closed, 1011L)
})

test_that("doorbell.max_body_bytes limits messages", {
  withr::local_options(doorbell.max_body_bytes = 100)
  got <- 0
  s <- local_app(
    router() |>
      route_websocket("/", \(ws) {
        ws$send("ready")
        ws$onMessage(\(binary, message) got <<- got + 1)
      })
  )
  x <- connect(s, "/")
  run_until(\() length(x$got$messages) == 1)
  x$client$send(strrep("x", 1000))
  expect_true(run_until(\() !is.null(x$got$closed)))
  expect_identical(got, 0)
})

test_that("a text message with a NUL closes only its connection", {
  s <- local_app(
    router() |>
      route_get("/", \() "ok") |>
      route_websocket("/ws", \(ws) ws$onMessage(\(binary, message) NULL))
  )
  con <- socketConnection("127.0.0.1", s$getPort(), open = "r+b")
  withr::defer(close(con))
  writeBin(
    charToRaw(paste0(
      "GET /ws HTTP/1.1\r\nhost: a\r\nconnection: upgrade\r\n",
      "upgrade: websocket\r\nsec-websocket-version: 13\r\n",
      "sec-websocket-key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n"
    )),
    con
  )
  # A masked text frame, with a zero mask, that contains "a\0b".
  writeBin(as.raw(c(0x81, 0x83, 0, 0, 0, 0, 0x61, 0, 0x62)), con)
  got <- raw()
  run_until(\() {
    got <<- c(got, readBin(con, "raw", 4096))
    grepl("contains NUL", rawToChar(got[got != 0]), useBytes = TRUE)
  })
  expect_match(rawToChar(got[got != 0]), "contains NUL", useBytes = TRUE)
  expect_identical(ask(s, "/")$body, "ok")
})

test_that("route_websocket() refuses pages from other sites", {
  s <- local_app(
    router() |>
      route_websocket("/ws", \(ws) NULL, origins = "https://example.com")
  )
  upgrade <- c(
    connection = "upgrade",
    upgrade = "websocket",
    `sec-websocket-version` = "13",
    `sec-websocket-key` = "dGhlIHNhbXBsZSBub25jZQ=="
  )
  headers <- c(upgrade, origin = "https://evil.example")
  expect_identical(ask(s, "/ws", headers = headers)$status, 403L)
  url <- sub("http", "ws", local_url("/ws", s$getPort()))
  ws <- websocket::WebSocket$new(
    url,
    headers = list(Origin = "https://example.com")
  )
  withr::defer(ws$close())
  expect_true(run_until(\() ws$readyState() == 1L))
})
