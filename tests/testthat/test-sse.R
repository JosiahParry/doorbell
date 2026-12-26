skip_if_not_installed("curl")

# Read an event stream until `until(text)` is TRUE, the response ends, or
# `timeout` seconds pass, while driving the later loop for the server.
# Returns the text received and whether the response ended.
read_stream <- function(url, until = function(text) FALSE, timeout = 5) {
  state <- new.env()
  state$text <- ""
  state$done <- FALSE
  h <- curl::new_handle()
  pool <- curl::new_pool()
  curl::curl_fetch_multi(
    url,
    pool = pool,
    handle = h,
    data = function(bytes, ...) {
      state$text <- paste0(state$text, rawToChar(bytes))
    },
    done = function(res) state$done <- TRUE,
    fail = function(msg) state$done <- TRUE
  )
  start <- Sys.time()
  while (
    !state$done &&
      !until(state$text) &&
      difftime(Sys.time(), start, units = "secs") < timeout
  ) {
    # With a timeout, curl waits up to a second for a quiet stream.
    curl::multi_run(timeout = 0, pool = pool)
    later::run_now(0.01)
  }
  if (!state$done) {
    curl::multi_cancel(h)
  }
  list(text = state$text, done = state$done, handle = h)
}

run_until <- function(cond, timeout = 5) {
  start <- Sys.time()
  while (!cond() && difftime(Sys.time(), start, units = "secs") < timeout) {
    later::run_now(0.01)
  }
  cond()
}

test_that("events are formatted and the stream ends on close()", {
  closed <- FALSE
  s <- serve(
    router() |>
      route("GET", "/events", function(req) {
        stream_events(function(stream) {
          stream$on_close(function() closed <<- TRUE)
          stream$send("a", event = "greet", id = "1")
          stream$send("multi\nline")
          stream$send(42)
          stream$comment("note")
          stream$close()
        })
      }),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())

  r <- read_stream(local_url("/events", s$getPort()))
  expect_true(r$done)
  expect_identical(
    r$text,
    paste0(
      "event: greet\nid: 1\ndata: a\n\n",
      "data: multi\ndata: line\n\n",
      "data: 42.0\n\n",
      ": note\n\n"
    )
  )
  headers <- curl::parse_headers_list(curl::handle_data(r$handle)$headers)
  expect_identical(headers$`content-type`, "text/event-stream")
  expect_identical(headers$`cache-control`, "no-cache")
  expect_true(run_until(function() closed))
})

test_that("a client disconnecting closes the stream and runs on_close", {
  closed <- FALSE
  s <- serve(
    router() |>
      route("GET", "/ticks", function(req) {
        stream_events(function(stream) {
          stream$on_close(function() closed <<- TRUE)
          tick <- function() {
            if (!stream$is_open()) {
              return()
            }
            stream$send("tick")
            later::later(tick, 0.02)
          }
          tick()
        })
      }),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())

  r <- read_stream(
    local_url("/ticks", s$getPort()),
    until = function(text) grepl("data: tick", text, fixed = TRUE)
  )
  expect_false(r$done)
  expect_match(r$text, "data: tick")
  expect_true(run_until(function() closed))
})

test_that("a stream closes when setup's promise resolves", {
  s <- serve(
    router() |>
      route("GET", "/once", function(req) {
        stream_events(function(stream) {
          stream$send("hi")
          promises::promise(function(resolve, reject) {
            later::later(function() resolve(NULL), 0.02)
          })
        })
      }),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())

  r <- read_stream(local_url("/once", s$getPort()))
  expect_identical(r$text, "data: hi\n\n")
  expect_true(r$done)
})

test_that("a coro async function streams until its promise resolves", {
  skip_if_not_installed("coro")
  closed <- FALSE
  s <- serve(
    router() |>
      route("GET", "/count", function(req) {
        stream_events(coro::async(function(stream) {
          stream$on_close(function() closed <<- TRUE)
          for (i in 1:3) {
            stream$send(i)
            await(coro::async_sleep(0.01))
          }
        }))
      }),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())

  r <- read_stream(
    local_url("/count", s$getPort()),
    until = function(text) grepl("data: 3", text, fixed = TRUE)
  )
  expect_identical(r$text, "data: 1\n\ndata: 2\n\ndata: 3\n\n")
  # The stream closes once the async function's promise resolves.
  expect_true(run_until(function() closed))
})

test_that("channels fan out published events without calling R", {
  news <- event_channel()
  calls <- 0L
  s <- serve(
    router() |>
      route("GET", "/news", news) |>
      route_fallback(function(req) {
        calls <<- calls + 1L
        "fallback"
      }),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())
  expect_identical(news$subscribers(), 0L)

  published <- FALSE
  r <- read_stream(
    local_url("/news", s$getPort()),
    until = function(text) {
      if (!published && news$subscribers() == 1L) {
        news$publish("first", event = "news")
        news$publish("second", id = "2")
        published <<- TRUE
      }
      grepl("second", text, fixed = TRUE)
    }
  )
  expect_identical(
    r$text,
    "event: news\ndata: first\n\nid: 2\ndata: second\n\n"
  )
  expect_identical(calls, 0L)
})

test_that("httpuv-style apps can return stream_events() too", {
  s <- startServer(
    "127.0.0.1",
    0,
    list(call = function(req) {
      stream_events(function(stream) {
        stream$send(req$PATH_INFO)
        stream$close()
      })
    })
  )
  on.exit(s$stop())

  r <- read_stream(local_url("/rook", s$getPort()))
  expect_identical(r$text, "data: /rook\n\n")
})

test_that("events convert objects as handlers do", {
  tag <- htmltools::tags$b("hi")
  sent <- list(
    c("a", "b"),
    list(user = "ann\n", n = 2L),
    data.frame(x = 1:2, y = c("a", "b")),
    list(),
    NULL,
    factor("z"),
    as.Date("2026-01-02"),
    c(k = "v"),
    "caf\u00e9",
    list("caf\u00e9"),
    tag
  )
  s <- serve(
    router() |>
      route_get("/events", \() {
        stream_events(function(stream) {
          for (x in sent) {
            stream$send(x)
          }
          expect_error(stream$send(mean), "Can't convert a function")
          expect_error(stream$send(
            redirect("/") |> promises::promise_resolve()
          ))
          stream$close()
        })
      }),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop())

  r <- read_stream(local_url("/events", s$getPort()))
  expect_identical(
    strsplit(r$text, "\n\n")[[1]],
    c(
      "data: a\ndata: b",
      "data: {\"user\":\"ann\\n\",\"n\":2}",
      "data: [{\"x\":1,\"y\":\"a\"},{\"x\":2,\"y\":\"b\"}]",
      "data: []",
      "data: null",
      "data: \"z\"",
      "data: \"2026-01-02\"",
      "data: \"v\"",
      "data: caf\u00e9",
      "data: [\"caf\u00e9\"]",
      "data: <b>hi</b>"
    )
  )
})
