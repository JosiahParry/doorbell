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
    curl::multi_run(timeout = 0.01, poll = TRUE, pool = pool)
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
            stream$write(as.raw(0:2))
            stream$write(c("ab", "c"))
            stream$write(raw())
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
          st$write("first;")
        })
      }),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())

  open_on_arrival <- NA
  r <- read_raw(
    local_url("/live", s$getPort()),
    until = function(b) {
      if (length(b) > 0) {
        open_on_arrival <<- stream$is_open()
      }
      length(b) > 0
    },
    timeout = 2
  )
  expect_identical(rawToChar(r$bytes), "first;")
  expect_false(r$done)
  expect_true(open_on_arrival)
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
          st$write("x")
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
  expect_false(stream$is_open())
  expect_false(stream$write("more"))
})

test_that("a promise returned by setup closes the stream when it settles", {
  s <- serve(
    router() |>
      route("GET", "/later", function(req) {
        stream_response(function(stream) {
          stream$write("a")
          promises::promise(function(resolve, reject) {
            later::later(
              function() {
                stream$write("b")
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

test_that("buffered() counts bytes not yet sent", {
  s <- serve(
    router() |>
      route("GET", "/big", function(req) {
        stream_response(function(stream) {
          expect_identical(stream$buffered(), 0)
          for (i in 1:20) {
            stream$write(raw(1e6))
          }
          expect_gt(stream$buffered(), 0)
          stream$close()
        })
      }),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())
  expect_length(fetch(local_url("/big", s$getPort()))$content, 2e7)
})

test_that("streams work from httpuv-style apps", {
  s <- startServer(
    "127.0.0.1",
    0,
    list(call = function(req) {
      stream_response(
        function(stream) {
          stream$write("hello")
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
              stream$write(ipc[i:min(i + 4095, length(ipc))])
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
