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

test_that("route_websocket() converts a parameter with a type", {
  s <- local_app(
    router() |>
      route_websocket("/rooms/{id:int}", \(ws, req) {
        ws$send(typeof(req$params$id))
      })
  )
  x <- connect(s, "/rooms/1")
  expect_true(run_until(\() length(x$got$messages) == 1))
  expect_identical(x$got$messages, "integer")
  x$client$close()
  expect_identical(ask(s, "/rooms/1")$status, 426L)
  expect_identical(ask(s, "/rooms/a")$status, 404L)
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

# Open `/ws`, write `bytes`, and return everything the server sends.
raw_socket <- function(
  s,
  bytes = raw(),
  method = "GET",
  version = "13",
  done = \(got) FALSE
) {
  con <- socketConnection("127.0.0.1", s$getPort(), open = "r+b")
  withr::defer(close(con))
  request <- paste0(
    method,
    " /ws HTTP/1.1\r\nhost: a\r\nconnection: upgrade\r\n",
    "upgrade: websocket\r\nsec-websocket-version: ",
    version,
    "\r\nsec-websocket-key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n"
  )
  got <- raw()
  collect <- \() got <<- c(got, readBin(con, "raw", 1000))
  writeBin(charToRaw(request), con)
  run_until(\() {
    collect()
    length(grepRaw("\r\n\r\n", got)) > 0
  })
  end <- grepRaw("\r\n\r\n", got) + 3L
  head <- rawToChar(got[seq_len(end)])
  got <- got[-seq_len(end)]
  if (length(bytes) > 0) {
    writeBin(bytes, con)
    run_until(\() {
      collect()
      length(got) >= 2 && length(got) >= 2 + as.integer(got[[2]])
    })
  }
  list(head = head, frame = got)
}

client_frame <- function(op, data) {
  c(as.raw(c(128 + op, 128 + length(data), 0, 0, 0, 0)), data)
}

test_that("the close code says why the connection ended", {
  s <- local_app(
    router() |>
      route_websocket("/ws", \(ws) {
        ws$onMessage(\(binary, message) {
          if (message == "long") {
            ws$close(4001L, strrep("\u00e9", 100))
          } else {
            suppressWarnings(ws$close(as.integer(message)))
          }
        })
      })
  )
  code <- function(bytes) {
    frame <- raw_socket(s, bytes)$frame
    expect_identical(frame[[1]], as.raw(0x88))
    sum(as.integer(frame[3:4]) * c(256, 1))
  }
  text <- \(x) client_frame(1, charToRaw(x))

  expect_equal(code(text("4001")), 4001)
  # Reserved codes never go to a client.
  expect_equal(code(text("1006")), 1001)
  expect_equal(code(text("0")), 1001)
  expect_equal(code(client_frame(1, as.raw(c(0xff, 0xfe)))), 1007)
  # Clients must mask what they send.
  expect_equal(code(as.raw(c(0x81, 1, 97))), 1002)

  # A close frame holds 125 bytes.
  frame <- raw_socket(s, text("long"))$frame
  expect_lte(as.integer(frame[[2]]), 125L)
  expect_true(validUTF8(rawToChar(frame[-(1:4)])))
})

test_that("a message over the limit closes with code 1009", {
  withr::local_options(doorbell.max_body_bytes = 5)
  s <- local_app(router() |> route_websocket("/ws", \(ws) NULL))
  frame <- raw_socket(s, client_frame(1, charToRaw("too long")))$frame
  expect_equal(sum(as.integer(frame[3:4]) * c(256, 1)), 1009)
})

test_that("doorbell refuses other WebSocket versions and methods", {
  s <- local_app(router() |> route_websocket("/ws", \(ws) NULL))
  expect_match(raw_socket(s)$head, "^HTTP/1.1 101")
  old <- raw_socket(s, version = "8")$head
  expect_match(old, "^HTTP/1.1 426")
  expect_match(old, "sec-websocket-version: 13")
  expect_match(raw_socket(s, method = "POST")$head, "^HTTP/1.1 400")
})
