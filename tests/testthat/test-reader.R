# Serve text as an event stream, one piece at a time, to test the parser.
serve_pieces <- function(pieces, env = parent.frame()) {
  sent <- 0L
  app <- router() |>
    route_get("/events", \() {
      stream_response(
        function(stream) {
          send <- function() {
            sent <<- sent + 1L
            if (sent <= length(pieces)) {
              stream$send(pieces[[sent]])
              later::later(send, 0.01)
            }
          }
          send()
        },
        "text/event-stream"
      )
    })
  local_app(app, env)
}

# Read `n` events from a server. Returns their fields.
read_n <- function(server, n, ..., path = "/events") {
  events <- list()
  reader <- read_events(
    local_url(path, server$getPort()),
    \(event) events[[length(events) + 1L]] <<- event,
    ...
  )
  on.exit(reader$close())
  expect_true(run_until(\() length(events) >= n))
  events
}

test_that("events have a type, data and an id", {
  server <- serve_pieces(paste0(
    "event: order\nid: 7\ndata: {\"item\":\"tea\",\"n\":[1,2]}\n\n",
    "data: one\ndata: two\n\n",
    "data\n\n",
    "id\ndata:no space\n\n",
    "data: caf\u00e9\n\n"
  ))
  events <- read_n(server, 5)
  expect_identical(
    events[[1]],
    list(type = "order", data = list(item = "tea", n = 1:2), id = "7")
  )
  expect_identical(
    events[[2]],
    list(type = "message", data = "one\ntwo", id = NULL)
  )
  expect_identical(events[[3]]$data, "")
  expect_identical(
    events[[4]],
    list(type = "message", data = "no space", id = NULL)
  )
  expect_identical(events[[5]]$data, "caf\u00e9")
})

test_that("line endings, comments and pieces don't matter", {
  text <- "\ufeff: hello\nevent: a\ndata: 1\ndata: 2\n\nnothing: x\n\ndata: 3\n\n"
  for (end in c("\n", "\r\n", "\r")) {
    bytes <- charToRaw(enc2utf8(gsub("\n", end, text, fixed = TRUE)))
    # Every byte alone.
    server <- serve_pieces(lapply(bytes, as.raw))
    events <- read_n(server, 2)
    expect_identical(events[[1]], list(type = "a", data = "1\n2", id = NULL))
    expect_identical(
      events[[2]],
      list(type = "message", data = "3", id = NULL)
    )
  }
})

test_that("text that only looks like JSON stays text", {
  server <- serve_pieces(paste0(
    "data: [DONE]\n\n",
    "data: {oops}\n\n",
    "data: 42\n\n",
    "data: ",
    strrep("[", 600),
    strrep("]", 600),
    "\n\n",
    "data: []\n\n"
  ))
  expect_silent(events <- read_n(server, 5))
  data <- lapply(events, `[[`, "data")
  expect_identical(data[1:3], list("[DONE]", "{oops}", "42"))
  expect_identical(nchar(data[[4]]), 1200L)
  expect_identical(data[[5]], list())
})

test_that("a reader connects again with the last id", {
  asked <- list()
  app <- router() |>
    route_get("/events", \(req) {
      asked <<- c(asked, list(req$header("last-event-id")))
      stream_events(function(stream) {
        stream$send("hi", id = length(asked), retry = 100)
        stream$close()
      })
    })
  start <- proc.time()[[3]]
  events <- read_n(local_app(app), 3)
  # The server asked for 0.1 seconds, not the default of 1 second.
  expect_lt(proc.time()[[3]] - start, 1)
  expect_identical(vapply(events, `[[`, "", "id"), c("1", "2", "3"))
  expect_identical(asked[1:3], list(NULL, "1", "2"))
})

test_that("an incomplete event doesn't count", {
  asked <- list()
  app <- router() |>
    route_get("/events", \(req) {
      asked <<- c(asked, list(req$header("last-event-id")))
      stream_response(
        function(stream) {
          stream$send(paste0(
            "retry: 100\nid: ",
            length(asked),
            "\ndata: all\n\nid: lost\ndata: half"
          ))
          stream$close()
        },
        "text/event-stream"
      )
    })
  events <- read_n(local_app(app), 2)
  expect_identical(vapply(events, `[[`, "", "data"), c("all", "all"))
  expect_identical(asked[1:2], list(NULL, "1"))
})

test_that("a reader waits for a server that starts later", {
  port <- randomPort()
  events <- list()
  reader <- read_events(
    local_url("/events", port),
    \(event) events <<- c(events, list(event$data))
  )
  on.exit(reader$close())
  for (i in 1:10) {
    later::run_now(0.01)
  }
  app <- router() |>
    route_get("/events", \() stream_events(\(stream) stream$send("hi")))
  server <- serve(app, port = port, block = FALSE, open = FALSE) |>
    suppressMessages()
  on.exit(server$stop(), add = TRUE)
  expect_true(run_until(\() length(events) > 0))
})

test_that("headers reach the server, and a redirect to another one hides them", {
  seen <- list()
  see <- function(req) {
    seen[[req$path()]] <<- list(
      key = req$header("x-key"),
      accept = req$header("accept")
    )
  }
  events <- function(req) {
    see(req)
    stream_events(\(stream) stream$send("hi"))
  }
  other <- local_app(router() |> route_get("/other", events))
  app <- router() |>
    route_get("/near", \() redirect("events")) |>
    route_get("/events", events) |>
    route_get("/far", \(req) {
      see(req)
      redirect(local_url("/other", other$getPort()))
    }) |>
    route_get("/loop", \() redirect("/loop"))
  server <- local_app(app)
  read_n(server, 1, headers = list(`X-Key` = "a"), path = "/near")
  read_n(server, 1, headers = c(`x-key` = "b"), path = "/far")
  expect_identical(
    seen[["/events"]],
    list(key = "a", accept = "text/event-stream")
  )
  expect_identical(seen[["/far"]]$key, "b")
  expect_identical(
    seen[["/other"]],
    list(key = NULL, accept = "text/event-stream")
  )
  read_events(local_url("/loop", server$getPort()), print)
  expect_message(
    run_until(\() length(.doorbell$readers) == 0),
    "302 Found, which leads nowhere"
  )
})

test_that("a refusal ends the reader, and a server error doesn't", {
  n <- 0L
  app <- router() |>
    route_get("/private", \() abort_request(401L)) |>
    route_get("/done", \() response(status = 204L)) |>
    route_get("/page", \() "hello") |>
    route_get("/busy", \() {
      n <<- n + 1L
      if (n < 3) {
        abort_request(503L)
      }
      stream_events(\(stream) stream$send("hi"))
    })
  server <- local_app(app)
  for (case in list(
    c("/private", "401 Unauthorized"),
    c("/done", "204 No Content"),
    c("/page", "the response isn't text/event-stream")
  )) {
    # The message doesn't contain the query, which may hold a key.
    url <- local_url(case[[1]], server$getPort())
    read_events(paste0(url, "?key=secret"), print)
    expect_message(
      run_until(\() length(.doorbell$readers) == 0),
      paste0("can't read events from ", url, ": ", case[[2]]),
      fixed = TRUE
    )
    expect_length(.doorbell$readers, 0)
  }
  expect_length(read_n(server, 1, path = "/busy"), 1)
})

test_that("read_events() checks its arguments", {
  expect_error(read_events("/events", print), "must start with http")
  expect_error(read_events("ftp://example.com", print), "must start with http")
  expect_error(read_events(1, print), "must be a single string")
  expect_error(read_events("http://a.b", 1), "must be a function")
  expect_error(
    read_events("http://a.b", print, headers = list("x")),
    "must have names"
  )
  expect_error(
    read_events("http://a.b", print, headers = list(a = "x\ny")),
    "header `a` is invalid"
  )
  expect_length(.doorbell$readers, 0)
})

test_that("a channel's events arrive without a server", {
  news <- event_channel(capacity = 1L)
  seen <- list()
  first <- read_events(news, \(event) seen <<- c(seen, list(event)))
  second <- read_events(news, \(event) NULL)
  expect_identical(news$subscribers(), 2L)
  second$close()
  expect_identical(news$publish(list(n = 1L), event = "count", id = 5), 1L)
  # More than its capacity, and more than one batch.
  for (i in 1:1000) {
    news$publish(as.character(i))
  }
  expect_true(run_until(\() length(seen) == 1001))
  expect_identical(
    seen[[1]],
    list(type = "count", data = list(n = 1L), id = "5")
  )
  expect_identical(
    vapply(seen[-1], `[[`, "", "data"),
    as.character(1:1000)
  )
  first$close()
  expect_identical(news$subscribers(), 0L)
  news$publish("nobody")
  later::run_now(0.05)
  expect_length(seen, 1001)
})

test_that("events after close() don't arrive", {
  news <- event_channel()
  seen <- character()
  reader <- read_events(news, function(event) {
    seen <<- c(seen, event$data)
    if (event$data == "2") {
      reader$close()
    }
  })
  for (i in 1:5) {
    news$publish(as.character(i))
  }
  for (i in 1:5) {
    later::run_now(0.01)
  }
  expect_identical(seen, c("1", "2"))
  # A second close() does nothing.
  expect_no_error(reader$close())
  expect_length(.doorbell$readers, 0)
})

test_that("the next event waits for a promise, and errors end nothing", {
  skip_if_not_installed("coro")
  news <- event_channel()
  log <- character()
  reader <- read_events(
    news,
    coro::async(function(event) {
      log <<- c(log, paste("start", event$data))
      await(coro::async_sleep(0.01))
      if (event$data == "2") {
        stop("no 2")
      }
      log <<- c(log, paste("end", event$data))
    })
  )
  on.exit(reader$close())
  for (i in 1:3) {
    news$publish(as.character(i))
  }
  expect_message(
    run_until(\() "end 3" %in% log),
    "doorbell: error in read_events(): no 2",
    fixed = TRUE
  )
  expect_identical(
    log,
    c("start 1", "end 1", "start 2", "start 3", "end 3")
  )

  seen <- character()
  plain <- read_events(news, function(event) {
    if (event$data == "a") {
      stop("no a")
    }
    seen <<- c(seen, event$data)
  })
  on.exit(plain$close(), add = TRUE)
  news$publish("a")
  news$publish("b")
  expect_message(run_until(\() length(seen) > 0), "no a")
  expect_identical(seen, "b")
})

test_that("a slow reader slows the server down and loses nothing", {
  n <- 100L
  sent <- 0L
  app <- router() |>
    route_get("/events", \() {
      stream_response(
        \(stream) {
          stream$send_chunks(function() {
            if (sent < n) {
              sent <<- sent + 1L
              sprintf("data: %d %s\n\n", sent, strrep("x", 1e6))
            }
          })
        },
        "text/event-stream"
      )
    })
  server <- local_app(app)
  release <- NULL
  seen <- integer()
  reader <- read_events(
    local_url("/events", server$getPort()),
    function(event) {
      seen <<- c(seen, as.integer(sub(" .*", "", event$data)))
      if (length(seen) == 1) {
        promises::promise(\(resolve, reject) release <<- resolve)
      }
    }
  )
  on.exit(reader$close())
  run_until(\() !is.null(release))
  for (i in 1:30) {
    later::run_now(0.02)
  }
  # 100 MB don't pile up while the first event waits.
  expect_lt(sent, 50)
  expect_identical(seen, 1L)
  release(NULL)
  expect_true(run_until(\() length(seen) == n))
  expect_identical(seen, seq_len(n))
})

test_that("`around` covers each group of events", {
  news <- event_channel()
  log <- character()
  add <- \(x) log <<- c(log, x)
  reader <- read_events(
    news,
    function(event) {
      add(event$data)
      if (event$data == "b") {
        promises::promise(\(resolve, reject) {
          later::later(\() resolve(1), 0.01)
        })
      } else if (event$data == "c") {
        stop("no c")
      }
    },
    around = function(run) {
      add("(")
      run()
      add(")")
      if ("c" %in% log) {
        stop("no page")
      }
    }
  )
  on.exit(reader$close())
  for (x in c("a", "b", "c", "d")) {
    news$publish(x)
  }
  messages <- capture_messages(run_until(\() "d" %in% log))
  expect_identical(log, c("(", "a", "b", ")", "(", "c", "d", ")"))
  expect_match(messages, "no c", all = FALSE)
  expect_match(messages, "no page", all = FALSE)

  # Events arrive even if `around` doesn't run them.
  seen <- NULL
  other <- read_events(
    news,
    \(event) seen <<- event$data,
    around = \(run) stop("oops")
  )
  on.exit(other$close(), add = TRUE)
  news$publish("e")
  suppressMessages(expect_true(run_until(\() identical(seen, "e"))))
})

# Run the event loop until `cond()`, as the console does after Ctrl-C.
run_past_interrupts <- function(cond) {
  end <- proc.time()[[3]] + 5
  while (!cond() && proc.time()[[3]] < end) {
    tryCatch(run_until(cond), interrupt = \(e) NULL)
  }
  cond()
}

test_that("an interrupt loses only the event it stops", {
  got <- list(integer(), integer(), integer())
  channels <- lapply(1:3, \(i) event_channel())
  readers <- lapply(1:3, function(i) {
    read_events(channels[[i]], function(event) {
      got[[i]] <<- c(got[[i]], as.integer(event$data))
      if (i == 1 && event$data == "2") rlang::interrupt()
    })
  })
  on.exit(
    for (reader in readers) {
      reader$close()
    }
  )
  publish <- function(values) {
    for (value in values) {
      for (channel in channels) {
        channel$publish(value)
      }
    }
  }
  publish(1:5)
  expect_true(run_past_interrupts(\() all(lengths(got) == 5)))
  publish(6:9)
  expect_true(run_past_interrupts(\() all(lengths(got) == 9)))
  expect_identical(got, rep(list(1:9), 3))
})

test_that("after an interrupt, the next event still waits for a promise", {
  running <- 0
  most <- 0
  n <- 0
  channel <- event_channel()
  reader <- read_events(
    channel,
    function(event) {
      n <<- n + 1
      running <<- running + 1
      most <<- max(most, running)
      promises::promise(\(resolve, reject) {
        later::later(\() resolve(running <<- running - 1), 0.02)
      })
    },
    around = function(run) {
      run()
      if (n == 1) rlang::interrupt()
    }
  )
  on.exit(reader$close())
  for (i in 1:4) {
    channel$publish(i)
  }
  expect_true(run_past_interrupts(\() n == 4 && running == 0))
  expect_identical(most, 1)
})

test_that("events that arrived before a refusal aren't lost", {
  asked <- 0
  app <- router() |>
    route_get("/events", \() {
      asked <<- asked + 1
      if (asked > 1) {
        return(response(status = 204L))
      }
      stream_events(function(stream) {
        for (i in 1:600) {
          stream$send(i, retry = 100)
        }
        stream$close()
      })
    })
  server <- local_app(app)
  got <- integer()
  read_events(local_url("/events", server$getPort()), function(event) {
    # Slower than the server, and with a promise now and then.
    got <<- c(got, as.integer(event$data))
    if (length(got) == 1) {
      promises::promise(\(resolve, reject) {
        later::later(\() resolve(NULL), 0.5)
      })
    }
  })
  expect_message(
    run_until(\() length(.doorbell$readers) == 0),
    "204 No Content"
  )
  expect_identical(got, 1:600)
})

test_that("a redirect can be relative, and keeps the last id", {
  seen <- list()
  events <- function(req) {
    seen <<- c(
      seen,
      paste0(req$path(), req$query_string(), " ", req$header("last-event-id"))
    )
    stream_events(\(stream) stream$send("hi"))
  }
  other <- local_app(router() |> route_get("/e", events))
  app <- router() |> route_get("/x/e", events) |> route_get("/e", events)
  targets <- list(
    "../e?next=http://a.b/c",
    "./e",
    "/e?next=http://a.b/c",
    "../../../x/./e"
  )
  for (i in seq_along(targets)) {
    app <- local({
      to <- targets[[i]]
      route_get(app, paste0("/x/", i), \() redirect(to))
    })
  }
  app <- app |>
    route_get("/q", \(req) {
      if (nzchar(req$query_string())) events(req) else redirect("?v=2")
    }) |>
    route_get("/far", \() redirect(local_url("/e", other$getPort())))
  server <- local_app(app)
  for (path in c(paste0("/x/", 1:4), "/q", "/far")) {
    read_n(server, 1, path = path, headers = list(`Last-Event-ID` = "7"))
  }
  expect_identical(
    unlist(seen),
    c(
      "/e?next=http://a.b/c 7",
      "/x/e 7",
      "/e?next=http://a.b/c 7",
      "/x/e 7",
      "/q?v=2 7",
      "/e 7"
    )
  )
})

test_that("an event that never ends stops the reader", {
  skip_on_cran()
  app <- router() |>
    route_get("/events", \() {
      stream_response(
        \(stream) stream$send_chunks(\() strrep("data", 250000)),
        "text/event-stream"
      )
    })
  server <- local_app(app)
  read_events(local_url("/events", server$getPort()), print)
  expect_message(
    run_until(\() length(.doorbell$readers) == 0),
    "an event is larger than 64 MB"
  )
})

test_that("a channel and its URL give the same events", {
  channel <- event_channel()
  server <- local_app(router() |> route_get("/events", channel))
  direct <- list()
  remote <- list()
  readers <- list(
    read_events(channel, \(event) direct <<- c(direct, list(event))),
    read_events(
      local_url("/events", server$getPort()),
      \(event) remote <<- c(remote, list(event))
    )
  )
  on.exit(
    for (reader in readers) {
      reader$close()
    }
  )
  expect_true(run_until(\() channel$subscribers() == 2))
  channel$publish("cr\r\nlf\rx", event = "a\nb", id = "7\n8")
  channel$publish("no id")
  channel$publish("empty", event = "", id = "")
  channel$publish(list(a = 1L))
  expect_true(run_until(\() length(remote) == 4 && length(direct) == 4))
  expect_identical(direct, remote)
  expect_identical(
    direct[[1]],
    list(type = "a b", data = "cr\nlf\nx", id = "7 8")
  )
  expect_null(direct[[2]]$id)
})
