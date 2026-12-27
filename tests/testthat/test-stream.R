skip_if_not_installed("curl")

# Read a response as it arrives until `until(bytes)` is TRUE, the response
# ends, or `timeout` seconds pass, while driving the later loop.
read_raw <- function(url, until = function(bytes) FALSE, timeout = 5) {
  state <- new.env()
  state$bytes <- raw()
  state$done <- FALSE
  h <- curl::new_handle()
  pool <- curl::new_pool()
  curl::curl_fetch_multi(
    url,
    pool = pool,
    handle = h,
    data = function(bytes, ...) state$bytes <- c(state$bytes, bytes),
    done = function(res) state$done <- TRUE,
    fail = function(msg) state$done <- TRUE
  )
  start <- Sys.time()
  while (
    !state$done &&
      !until(state$bytes) &&
      difftime(Sys.time(), start, units = "secs") < timeout
  ) {
    curl::multi_run(timeout = 0, pool = pool)
    later::run_now(0.01)
  }
  if (!state$done) {
    curl::multi_cancel(h)
  }
  list(bytes = state$bytes, done = state$done, handle = h)
}

test_that("chunks are sent in order with the given status and headers", {
  closed <- FALSE
  s <- serve(
    router() |>
      route("GET", "/data", function(req) {
        stream_response(
          function(stream) {
            stream$on_close(function() closed <<- TRUE)
            stream$send(as.raw(0:2))
            stream$send(c("ab", "c"))
            stream$send(raw())
            stream$close()
          },
          content_type = "application/x-test",
          status = 201L,
          headers = list("X-Test" = "stream")
        )
      }),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())

  r <- fetch(local_url("/data", s$getPort()))
  headers <- curl::parse_headers_list(r$headers)
  expect_equal(r$status_code, 201)
  expect_identical(headers$`content-type`, "application/x-test")
  expect_identical(headers$`x-test`, "stream")
  expect_identical(headers$`transfer-encoding`, "chunked")
  expect_null(headers$`content-encoding`)
  expect_identical(r$content, c(as.raw(0:2), charToRaw("abc")))
  later::run_now(0.1)
  expect_true(closed)
})

test_that("chunks reach the client before the stream closes", {
  stream <- NULL
  s <- serve(
    router() |>
      route("GET", "/live", function(req) {
        stream_response(function(st) {
          stream <<- st
          st$send("first;")
        })
      }),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())

  is_sent <- FALSE
  r <- read_raw(
    local_url("/live", s$getPort()),
    until = function(b) {
      if (length(b) > 0 && !is_sent) {
        stream$send("second;")
        is_sent <<- TRUE
      }
      endsWith(rawToChar(b), "second;")
    },
    timeout = 2
  )
  expect_identical(rawToChar(r$bytes), "first;second;")
  expect_false(r$done)
})

test_that("a client disconnect closes the stream and runs on_close", {
  stream <- NULL
  closed <- FALSE
  s <- serve(
    router() |>
      route("GET", "/live", function(req) {
        stream_response(function(st) {
          stream <<- st
          st$on_close(function() closed <<- TRUE)
          st$send("x")
        })
      }),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())

  read_raw(local_url("/live", s$getPort()), until = function(b) length(b) > 0)
  start <- Sys.time()
  while (!closed && difftime(Sys.time(), start, units = "secs") < 5) {
    later::run_now(0.01)
  }
  expect_true(closed)
  error <- NULL
  promises::catch(stream$send("more"), \(e) error <<- e)
  later::run_now(0.1)
  expect_s3_class(error, "doorbell_stream_closed")
})

test_that("a promise returned by setup closes the stream when it settles", {
  s <- serve(
    router() |>
      route("GET", "/later", function(req) {
        stream_response(function(stream) {
          stream$send("a")
          promises::promise(function(resolve, reject) {
            later::later(
              function() {
                stream$send("b")
                resolve(NULL)
              },
              0.1
            )
          })
        })
      }),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())

  r <- read_raw(local_url("/later", s$getPort()))
  expect_true(r$done)
  expect_identical(rawToChar(r$bytes), "ab")
})

# Start an app with one route, and read it with a separate `curl` process, which
# is the only way to have a slow client.
read_slowly <- function(setup, ..., envir = parent.frame()) {
  skip_on_cran()
  skip_if(!nzchar(Sys.which("curl")))
  s <- serve(
    router() |> route_get("/", \() stream_response(setup)),
    port = 0,
    block = FALSE
  )
  withr::defer(s$stop(), envir = envir)
  out <- withr::local_tempfile(.local_envir = envir)
  args <- c(
    "-s",
    "--limit-rate",
    "15M",
    "-o",
    out,
    ...,
    local_url("/", s$getPort())
  )
  list(process = callr::process$new(Sys.which("curl"), args), out = out)
}

run_while <- function(cond, timeout = 10) {
  start <- Sys.time()
  while (cond() && difftime(Sys.time(), start, units = "secs") < timeout) {
    later::run_now(0.01)
  }
  expect_false(cond())
}

test_that("send() waits for a slow client", {
  skip_if_not_installed("coro")
  data <- as.raw(rep(0:249, 4000))
  sent <- 0
  most <- 0
  client <- read_slowly(coro::async(function(stream) {
    for (i in 1:30) {
      await(stream$send(data))
      sent <<- sent + length(data)
      received <- file.size(client$out)
      most <<- max(most, sent - if (is.na(received)) 0 else received)
    }
  }))
  run_while(\() client$process$is_alive())
  expect_identical(
    readBin(client$out, "raw", 4e7),
    rep(data, 30)
  )
  # The system has buffers of its own, of a few MB.
  expect_lt(most, 1.5e7)
  expect_length(ls(.doorbell$streams), 0)
})

# A function that returns `chunk` `n` times, and then NULL.
repeat_chunk <- function(chunk, n) {
  function() {
    if (n > 0) {
      n <<- n - 1
      chunk
    }
  }
}

test_that("send_chunks() waits for a slow client", {
  data <- as.raw(rep(0:249, 4000))
  made <- 0
  most <- 0
  client <- read_slowly(function(stream) {
    next_chunk <- repeat_chunk(data, 30)
    stream$send_chunks(function() {
      received <- file.size(client$out)
      most <<- max(most, made - if (is.na(received)) 0 else received)
      made <<- made + length(data)
      next_chunk()
    })
  })
  run_while(\() client$process$is_alive())
  expect_identical(readBin(client$out, "raw", 4e7), rep(data, 30))
  expect_lt(most, 1.5e7)
  expect_length(ls(.doorbell$streams), 0)
})

test_that("send_chunks() ends at an empty chunk", {
  for (end in list(NULL, raw(), character(), data.frame(x = integer()))) {
    chunks <- list("a", list(row = 1L), end, "never")
    i <- 0
    client <- read_slowly(function(stream) {
      stream$send_chunks(\() chunks[[i <<- i + 1]])
    })
    run_while(\() client$process$is_alive())
    expect_identical(readLines(client$out), "a{\"row\":1}")
  }
})

test_that("send_chunks() works in an async function", {
  skip_if_not_installed("coro")
  client <- read_slowly(coro::async(function(stream) {
    await(stream$send("first;"))
    stream$send_chunks(repeat_chunk(raw(1e6), 5))
  }))
  run_while(\() client$process$is_alive())
  expect_equal(file.size(client$out), 5e6 + 6)
})

test_that("send_chunks() lets R do other work while it makes chunks", {
  others <- 0
  client <- read_slowly(function(stream) {
    next_chunk <- repeat_chunk("x", 20)
    stream$send_chunks(function() {
      later::later(\() others <<- others + 1)
      Sys.sleep(0.02)
      next_chunk()
    })
  })
  run_while(\() file.size(client$out) %in% c(NA, 0))
  # Without a pause, all other work would wait for the last chunk.
  expect_gt(others, 0)
  run_while(\() client$process$is_alive())
  expect_identical(readLines(client$out, warn = FALSE), strrep("x", 20))
})

test_that("send_chunks() stops when the client leaves, and cleans up once", {
  closed <- 0
  after <- 0
  expect_no_message(
    {
      client <- read_slowly(
        function(stream) {
          stream$on_close(\() closed <<- closed + 1)
          stream$send_chunks(function() {
            after <<- after + closed
            raw(1e6)
          })
        },
        "--max-time",
        "0.3"
      )
      run_while(\() closed == 0)
      later::run_now(0.1)
    },
    message = "error"
  )
  expect_equal(closed, 1)
  expect_equal(after, 0)
})

test_that("an error in send_chunks() leaves the response incomplete, with a message", {
  n <- 0
  expect_message(
    {
      client <- read_slowly(function(stream) {
        stream$send_chunks(function() {
          n <<- n + 1
          if (n == 8) stop("no more rows") else raw(1e6)
        })
      })
      run_while(\() client$process$is_alive())
    },
    "error in stream_response(): no more rows",
    fixed = TRUE
  )
  # What a slow client has not taken yet is lost.
  expect_lte(file.size(client$out), 7e6)
  # curl: "transfer closed with outstanding read data remaining"
  expect_equal(client$process$get_exit_status(), 18)
})

test_that("a chunk arrives if the function fails right after it", {
  expect_message(
    {
      client <- read_slowly(function(stream) {
        stream$send("a")
        stop("no more rows")
      })
      run_while(\() client$process$is_alive())
    },
    "error in stream_response(): no more rows",
    fixed = TRUE
  )
  expect_identical(readLines(client$out, warn = FALSE), "a")
  expect_equal(client$process$get_exit_status(), 18)
})

test_that("send() without await queues everything", {
  client <- read_slowly(function(stream) {
    for (i in 1:12) {
      stream$send(raw(1e6))
    }
    stream$close()
  })
  run_while(\() client$process$is_alive())
  expect_equal(file.size(client$out), 1.2e7)
})

test_that("an async function stops without a message when the client leaves", {
  skip_if_not_installed("coro")
  cleaned <- FALSE
  sent <- 0
  expect_no_message(
    {
      client <- read_slowly(
        coro::async(function(stream) {
          on.exit(cleaned <<- TRUE)
          repeat {
            await(stream$send(raw(1e6)))
            sent <<- sent + 1
          }
        }),
        "--max-time",
        "0.3"
      )
      run_while(\() !cleaned)
    },
    message = "error"
  )
  expect_gt(sent, 0)
  expect_length(ls(.doorbell$streams), 0)
})

test_that("the response ends after an async function that never waits", {
  skip_if_not_installed("coro")
  setups <- list(
    coro::async(function(stream) {
      stream$send("a")
      stream$send("b")
    }),
    coro::async(function(stream) {
      for (x in c("a", "b")) {
        stream$send(x)
      }
    })
  )
  for (setup in setups) {
    client <- read_slowly(setup)
    run_while(\() client$process$is_alive())
    expect_identical(readLines(client$out, warn = FALSE), "ab")
  }
})

test_that("an error in an async function leaves the response incomplete, with a message", {
  skip_if_not_installed("coro")
  expect_message(
    {
      client <- read_slowly(coro::async(function(stream) {
        await(stream$send("a"))
        stop("no more rows")
      }))
      run_while(\() client$process$is_alive())
    },
    "error in stream_response(): no more rows",
    fixed = TRUE
  )
  expect_identical(readLines(client$out, warn = FALSE), "a")
  expect_equal(client$process$get_exit_status(), 18)
})

test_that("objects are lines of JSON", {
  s <- serve(
    router() |>
      route_get("/", \() {
        stream_response(function(stream) {
          stream$send(list(row = 1L))
          stream$send(data.frame(x = 1:2))
          stream$send(c(k = "v"))
          stream$send("caf\u00e9")
          expect_error(stream$send(mean), "Can't convert a function")
          stream$close()
        })
      }),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())
  body <- rawToChar(fetch(local_url("/", s$getPort()))$content)
  Encoding(body) <- "UTF-8"
  expect_identical(
    body,
    "{\"row\":1}\n[{\"x\":1},{\"x\":2}]\n\"v\"\ncaf\u00e9"
  )
})

test_that("streams work from httpuv-style apps", {
  s <- startServer(
    "127.0.0.1",
    0,
    list(call = function(req) {
      stream_response(
        function(stream) {
          stream$send("hello")
          stream$close()
        },
        content_type = "text/plain"
      )
    })
  )
  on.exit(stopServer(s))
  expect_identical(
    rawToChar(fetch(local_url("/", s$getPort()))$content),
    "hello"
  )
})

test_that("an Arrow IPC stream arrives intact in chunks", {
  skip_if_not_installed("nanoarrow")
  df <- data.frame(x = 1:3000, y = rep(c("a", "b", "c"), 1000))
  con <- rawConnection(raw(), "wb")
  nanoarrow::write_nanoarrow(df, con)
  ipc <- rawConnectionValue(con)
  close(con)
  s <- serve(
    router() |>
      route("GET", "/arrow", function(req) {
        stream_response(
          function(stream) {
            starts <- seq(1, length(ipc), by = 4096)
            for (i in starts) {
              stream$send(ipc[i:min(i + 4095, length(ipc))])
            }
            stream$close()
          },
          content_type = "application/vnd.apache.arrow.stream"
        )
      }),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())

  r <- fetch(local_url("/arrow", s$getPort()))
  expect_identical(r$content, ipc)
  out <- as.data.frame(nanoarrow::read_nanoarrow(r$content))
  expect_identical(out, df)
})

test_that("stream_response() validates setup", {
  expect_error(stream_response("x"), "function")
})
