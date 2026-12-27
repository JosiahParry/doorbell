# Reads the whole body, and answers with the size of each chunk. `seen` gets the
# chunks.
collect <- function(seen) {
  stream_request(function(req, stream) {
    read <- function(chunk) {
      if (is.null(chunk)) {
        return(list(sizes = I(lengths(seen$chunks))))
      }
      seen$chunks <- c(seen$chunks, list(chunk))
      promises::then(stream$next_chunk(), read)
    }
    promises::then(stream$next_chunk(), read)
  })
}

# A client that sends whatever a test writes.
local_client <- function(server, ..., env = parent.frame()) {
  con <- socketConnection("127.0.0.1", server$getPort(), open = "r+b")
  withr::defer(try(close(con), silent = TRUE), envir = env)
  writeLines(c(..., "Host: x", ""), con, sep = "\r\n")
  con
}

test_that("a handler gets the whole body in chunks of at most 1 MB", {
  bytes <- as.raw(sample(0:255, 3.5 * 1024^2, TRUE))
  seen <- new.env()
  s <- local_app(router() |> route_post("/", collect(seen)))
  r <- ask(s, "/", "POST", body = bytes)
  expect_identical(r$status, 200L)
  expect_identical(do.call(c, seen$chunks), bytes)
  expect_lte(max(lengths(seen$chunks)), 1024^2)

  # Without a Content-Length.
  seen$chunks <- NULL
  chunked <- list(`Transfer-Encoding` = "chunked")
  r <- ask(s, "/", "POST", chunked, bytes)
  expect_identical(r$status, 200L)
  expect_identical(do.call(c, seen$chunks), bytes)
})

test_that("next_chunk() is NULL from the end of the body on", {
  s <- local_app(
    router() |>
      route_post(
        "/",
        stream_request(function(stream) {
          chunks <- list(
            stream$next_chunk(),
            stream$next_chunk(),
            stream$next_chunk()
          )
          promises::promise_all(.list = chunks) |>
            promises::then(\(x) paste(lengths(x), collapse = " "))
        })
      )
  )
  expect_identical(ask(s, "/", "POST", body = "abc")$body, "3 0 0")
  expect_identical(ask(s, "/", "POST", body = "")$body, "0 0 0")
})

test_that("a coro async function can wait for chunks", {
  skip_if_not_installed("coro")
  path <- withr::local_tempfile()
  s <- local_app(
    router() |>
      route_post(
        "/import",
        stream_request(coro::async(function(req, stream) {
          file <- file(path, "wb")
          on.exit(close(file))
          chunk <- await(stream$next_chunk())
          while (!is.null(chunk)) {
            writeBin(chunk, file)
            chunk <- await(stream$next_chunk())
          }
          "Received"
        }))
      )
  )
  bytes <- as.raw(sample(0:255, 2e6, TRUE))
  expect_identical(ask(s, "/import", "POST", body = bytes)$body, "Received")
  expect_identical(raw_file_content(path), bytes)
})

test_that("a slow client's bytes don't wait for a full chunk", {
  seen <- new.env()
  s <- local_app(router() |> route_post("/", collect(seen)))
  con <- local_client(s, "POST / HTTP/1.1", "Content-Length: 6")
  writeChar("abc", con, eos = NULL)
  run_until(\() length(seen$chunks) == 1)
  expect_identical(seen$chunks, list(charToRaw("abc")))
  writeChar("def", con, eos = NULL)
  run_until(\() length(seen$chunks) == 2)
  expect_identical(seen$chunks[[2]], charToRaw("def"))
})

test_that("next_chunk() rejects when the client leaves", {
  seen <- new.env()
  s <- local_app(
    router() |>
      route_post(
        "/",
        stream_request(function(stream) {
          # The first two fail together, and the last asks after that.
          stream$next_chunk() |>
            promises::then(\(chunk) {
              seen$first <- chunk
              seen$waiting <- TRUE
              later <- stream$next_chunk()
              stream$next_chunk() |> promises::catch(\(e) seen$second <- e)
              later
            }) |>
            promises::catch(\(e) {
              seen$error <- e
              stream$next_chunk()
            }) |>
            promises::catch(\(e) {
              seen$after <- e
              "ended"
            })
        })
      )
  )
  con <- local_client(s, "POST / HTTP/1.1", "Content-Length: 6")
  writeChar("abc", con, eos = NULL)
  run_until(\() isTRUE(seen$waiting))
  expect_identical(seen$first, charToRaw("abc"))
  close(con)
  run_until(\() !is.null(seen$after))
  for (name in c("second", "error", "after")) {
    expect_match(conditionMessage(seen[[name]]), "before its whole body")
  }
  expect_length(ls(.doorbell$chunks), 0)
})

test_that("next_chunk() rejects when the server stops", {
  seen <- new.env()
  s <- local_app(
    router() |>
      route_post(
        "/",
        stream_request(function(stream) {
          seen$stream <- stream
          stream$next_chunk() |>
            promises::catch(\(e) {
              seen$error <- e
              "ended"
            })
        })
      )
  )
  local_client(s, "POST / HTTP/1.1", "Content-Length: 6")
  run_until(\() !is.null(seen$stream))
  s$stop()
  run_until(\() !is.null(seen$error))
  expect_match(conditionMessage(seen$error), "before its whole body")
  # Asking for the first time after the server stopped.
  seen$stream$next_chunk() |> promises::catch(\(e) seen$after <- e)
  run_until(\() !is.null(seen$after))
  expect_match(conditionMessage(seen$after), "before its whole body")
})

test_that("a body over the limit gets a 413", {
  withr::local_options(doorbell.max_body_bytes = 1000)
  seen <- new.env()
  s <- local_app(
    router() |>
      route_post(
        "/",
        stream_request(function(stream) {
          seen$runs <- c(seen$runs, 1)
          read <- function(chunk) {
            if (is.null(chunk)) {
              "whole"
            } else {
              promises::then(stream$next_chunk(), read)
            }
          }
          promises::then(stream$next_chunk(), read) |>
            promises::catch(\(e) {
              seen$error <- e
              "never sent"
            })
        })
      )
  )
  expect_identical(ask(s, "/", "POST", body = strrep("a", 1000))$body, "whole")
  expect_identical(ask(s, "/", "POST", body = strrep("a", 1001))$status, 413L)
  # The size was in a header, so the handler didn't run.
  expect_length(seen$runs, 1)

  chunked <- list(`Transfer-Encoding` = "chunked")
  r <- ask(s, "/", "POST", chunked, strrep("a", 1000))
  expect_identical(r$body, "whole")
  r <- ask(s, "/", "POST", chunked, strrep("a", 1001))
  expect_identical(r$status, 413L)
  run_until(\() !is.null(seen$error))
  expect_match(conditionMessage(seen$error), "before its whole body")
})

test_that("layers run before the body arrives", {
  seen <- new.env()
  s <- local_app(
    router() |>
      route_post(
        "/",
        collect(seen),
        layers = list(\(req) {
          seen$body <- list(req$body)
          if (is.null(req$header("x-key"))) response("no", 401L)
        })
      )
  )
  # The client waits for permission to send the body, and never gets it.
  headers <- c("Content-Length: 6", "Expect: 100-continue")
  con <- local_client(s, "POST / HTTP/1.1", headers)
  run_until(\() socketSelect(list(con), timeout = 0))
  expect_identical(readLines(con, 1), "HTTP/1.1 401 Unauthorized")
  expect_identical(seen$body, list(NULL))
  expect_null(seen$chunks)

  # Here the body is on its way, and the client still gets the answer.
  big <- raw(5e6)
  expect_identical(ask(s, "/", "POST", body = big)$status, 401L)
  expect_null(seen$chunks)
  r <- ask(s, "/", "POST", list(`x-key` = "a"), big)
  expect_identical(r$status, 200L)
  expect_identical(sum(lengths(seen$chunks)), 5000000L)
})

test_that("a handler can answer before the end of the body", {
  seen <- new.env()
  s <- local_app(
    router() |>
      route_post(
        "/",
        stream_request(function(req, stream) {
          seen$body <- list(req$body)
          seen$stream <- stream
          promises::then(stream$next_chunk(), \(chunk) response("enough", 422L))
        })
      )
  )
  r <- ask(s, "/", "POST", body = raw(2e7))
  expect_identical(r$status, 422L)
  expect_identical(r$body, "enough")
  expect_identical(seen$body, list(NULL))
  seen$stream$next_chunk() |> promises::catch(\(e) seen$error <- e)
  run_until(\() !is.null(seen$error))
  expect_match(conditionMessage(seen$error), "before its whole body")
})

test_that("an error in the handler gets a 500", {
  s <- local_app(
    router() |>
      route_post("/", stream_request(\(stream) stop("full disk")))
  )
  expect_message(r <- ask(s, "/", "POST", body = raw(5e6)), "full disk")
  expect_identical(r$status, 500L)
})

test_that("nested routers and the fallback can stream", {
  seen <- new.env()
  s <- local_app(
    router() |>
      nest_router(
        "/files/{id}",
        router() |>
          route_put("/content", collect(seen)),
        layers = list(\(req) {
          seen$id <- req$params$id
          NULL
        })
      ) |>
      route_fallback(collect(seen))
  )
  ask(s, "/files/7/content", "PUT", body = "abc")
  expect_identical(seen$id, "7")
  ask(s, "/other", "POST", body = "def")
  expect_identical(seen$chunks, list(charToRaw("abc"), charToRaw("def")))
  # Without a body, the first chunk is the end.
  seen$chunks <- NULL
  expect_identical(ask(s, "/other")$body, "{\"sizes\":[]}")
})

test_that("stream_request() checks its handler and route", {
  expect_snapshot(error = TRUE, {
    stream_request("a")
    route_get(router(), "/", stream_request(\(stream) 1))
    route(router(), c("POST", "HEAD"), "/", stream_request(\(stream) 1))
    router() |>
      route_post("/", stream_request(\(chunk) 1)) |>
      serve(port = 0, block = FALSE)
  })
})
