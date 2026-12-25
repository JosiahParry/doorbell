skip_if_not_installed("curl")

test_that("context values reach handlers, hooks and each other", {
  calls <- 0
  s <- local_app(
    router() |>
      add_context(
        greeting = "Hello",
        nothing = NULL,
        name = \(req) {
          calls <<- calls + 1
          req$header("x-name")
        },
        line = \(greeting, name) paste(greeting, name)
      ) |>
      route_get("/", \(line, name, nothing, x = 1) {
        list(line = line, name = name, nothing = is.null(nothing), x = x)
      }) |>
      route_get("/unused", \() "ok") |>
      route_get("/named", \(context) {
        c(context("name"), context("other", "default"))
      })
  )
  r <- ask(s, "/", headers = list(`X-Name` = "Ann"))
  expect_identical(
    r$body,
    '{"line":"Hello Ann","name":"Ann","nothing":true,"x":1.0}'
  )
  expect_identical(calls, 1)
  ask(s, "/unused")
  expect_identical(calls, 1)
  expect_identical(
    ask(s, "/named", headers = list(`X-Name` = "Bo"))$body,
    "Bo\ndefault"
  )
})

test_that("doorbell waits for a promise in the context", {
  soon <- function(value) {
    promises::promise(\(resolve, reject) later::later(\() resolve(value), 0.02))
  }
  calls <- 0
  s <- local_app(
    router() |>
      add_context(
        user = \(req) {
          calls <<- calls + 1
          soon(if (!is.null(req$header("x-user"))) list(name = "Ann"))
        },
        name = \(user) user$name
      ) |>
      on_request(\(user) if (is.null(user)) respond("Who?", 401L)) |>
      route_get("/", \(name, user) paste(name, user$name)) |>
      route_get("/lookup", \(context) context("name")) |>
      on_response(\(response, name) {
        set_header(response, "X-Name", name %||% "nobody")
      })
  )
  r <- ask(s, "/")
  expect_identical(r$status, 401L)
  expect_identical(r$headers$`x-name`, "nobody")
  r <- ask(s, "/", headers = list(`X-User` = "1"))
  expect_identical(r$body, "Ann Ann")
  expect_identical(r$headers$`x-name`, "Ann")
  expect_identical(calls, 2)
  expect_identical(
    ask(s, "/lookup", headers = list(`X-User` = "1"))$body,
    "Ann"
  )

  s <- local_app(
    router() |>
      add_context(user = \() soon("Ann"), broken = \() {
        promises::promise_reject("no database")
      }) |>
      route_get("/", \(context) context("user")) |>
      route_get("/broken", \(broken) "never")
  )
  expect_message(r <- ask(s, "/"), "is a promise")
  expect_identical(r$status, 500L)
  expect_message(r <- ask(s, "/broken"), "no database")
  expect_identical(r$status, 500L)
})

test_that("hooks run in order", {
  seen <- character()
  note <- function(x) {
    force(x)
    function() {
      seen <<- c(seen, x)
      NULL
    }
  }
  inner <- router() |>
    on_request(note("in 3")) |>
    on_response(note("out 3")) |>
    route_get("/", \() note("handler")())
  s <- local_app(
    router() |>
      on_request(note("in 1")) |>
      on_response(note("out 1")) |>
      nest_router("/x", inner) |>
      on_request(note("in 2")) |>
      on_response(note("out 2")) |>
      route_get("/fixed", "fixed")
  )
  ask(s, "/x")
  expect_identical(
    seen,
    c("in 1", "in 2", "in 3", "handler", "out 3", "out 2", "out 1")
  )
  seen <- character()
  expect_identical(ask(s, "/fixed")$body, "fixed")
  expect_identical(seen, c("in 1", "in 2", "out 2", "out 1"))
})

test_that("on_response() sees every response", {
  statuses <- integer()
  s <- local_app(
    router() |>
      on_request(\(query) if (!is.null(query$stop)) respond("No", 403L)) |>
      on_request(\(query) if (!is.null(query$fail)) stop("hook failed")) |>
      on_response(\(response) {
        statuses <<- c(statuses, response$status)
        NULL
      }) |>
      route_get("/", \() "ok") |>
      route_get("/later", \() promises::promise_resolve("later")) |>
      route_get("/abort", \() abort_request(404L)) |>
      route_get("/error", \() stop("oops"))
  )
  expect_identical(ask(s, "/")$body, "ok")
  expect_identical(ask(s, "/later")$body, "later")
  expect_identical(ask(s, "/?stop=1")$body, "No")
  expect_identical(ask(s, "/abort")$status, 404L)
  expect_message(ask(s, "/error"), "oops")
  expect_message(ask(s, "/?fail=1"), "hook failed")
  expect_identical(statuses, c(200L, 200L, 403L, 404L, 500L, 500L))
})

test_that("a hook that returns something else stops the request", {
  calls <- 0
  handler <- function() {
    calls <<- calls + 1
    "secret"
  }
  refuse <- function(value) {
    s <- local_app(
      router() |> on_request(\() value) |> route_get("/", handler)
    )
    log <- capture_messages(r <- ask(s, "/"))
    expect_match(paste(log, collapse = ""), "on_request")
    r$status
  }
  expect_identical(refuse(list(error = "no")), 500L)
  expect_identical(refuse(FALSE), 500L)
  expect_identical(refuse("no"), 500L)
  expect_identical(refuse(promises::promise_resolve(TRUE)), 500L)
  expect_identical(calls, 0)

  s <- local_app(
    router() |> on_response(\(response) "text") |> route_get("/", handler)
  )
  expect_message(r <- ask(s, "/"), "on_response")
  expect_identical(r$status, 500L)
})

test_that("on_error() replaces the default error response", {
  inner <- router() |>
    route_get("/a", \() stop("inner")) |>
    on_error(\(error) respond(conditionMessage(error), 502L))
  s <- local_app(
    router() |>
      add_context(app = "shop") |>
      nest_router("/in", inner) |>
      route_get("/b", \() stop("outer")) |>
      route_get("/c", \() abort_request(418L)) |>
      route_get("/d", \() promises::promise_reject("later")) |>
      on_error(\(error, req, app) list(path = req$path(), app = app))
  )
  expect_identical(ask(s, "/in/a")$status, 502L)
  expect_identical(ask(s, "/in/a")$body, "inner")
  expect_identical(ask(s, "/b")$body, '{"path":"/b","app":"shop"}')
  expect_identical(ask(s, "/c")$status, 418L)
  expect_identical(ask(s, "/d")$body, '{"path":"/d","app":"shop"}')
})

test_that("an inner router's values win", {
  inner <- router() |>
    add_context(name = "inner") |>
    route_get("/", \(name, both) paste(name, both))
  s <- local_app(
    router() |>
      add_context(name = "outer", both = \(name) toupper(name)) |>
      nest_router("/in", router() |> nest_router("/deep", inner)) |>
      route_get("/", \(name, both) paste(name, both))
  )
  expect_identical(ask(s, "/")$body, "outer OUTER")
  expect_identical(ask(s, "/in/deep")$body, "inner INNER")
})

test_that("serve() refuses routers that can't work", {
  start <- \(app) serve(app, port = 0, block = FALSE)
  checked <- router() |> on_request(\() NULL)
  expect_snapshot(error = TRUE, {
    add_context(router(), 1)
    add_context(router(), req = 1)
    add_context(router(), size = length)
    start(
      router() |> add_context(a = \(b) b, b = \(a) a) |> route_get("/", \(a) a)
    )
    start(router() |> add_context(a = \(b) b) |> route_get("/", \(a) a))
    start(router() |> on_request(\(who) NULL) |> route_get("/", "a"))
    start(router() |> add_context(id = 1) |> route_get("/{id}", \(id) id))
    start(
      router() |>
        add_context(user = \(req) 1, name = \(user) user) |>
        route_get("/", \(name) name, cache = 5)
    )
    start(checked |> route_get("/a", \() "a", cache = 5))
    start(checked |> route_static("/files", tempdir()))
    nest_router(router(), "/x", checked |> route_static("/files", tempdir()))
    nest_router(router(), "/x", router() |> allow_cors())
  })
  s <- local_app(
    router() |> add_context(a = 1L) |> route_get("/", \(a) a, cache = 5)
  )
  expect_identical(ask(s, "/")$body, "1")
})

test_that("on_request() refuses event channels and WebSockets", {
  skip_if_not_installed("websocket")
  news <- event_channel()
  opened <- character()
  inner <- router() |>
    on_request(\(user) if (is.null(user)) respond("Who?", 401L)) |>
    route_get("/news", news) |>
    route_websocket("/socket/{room}", \(ws, user, room) {
      opened <<- c(opened, paste(user, room))
      ws$send(user)
    })
  s <- local_app(
    router() |>
      add_context(user = \(query) {
        promises::promise_resolve(query$user)
      }) |>
      nest_router("/x", inner)
  )
  expect_identical(ask(s, "/x/news")$status, 401L)
  expect_identical(news$subscribers(), 0L)

  connect <- function(path) {
    got <- NULL
    ws <- websocket::WebSocket$new(
      sub("http", "ws", local_url(path, s$getPort())),
      autoConnect = FALSE
    )
    ws$onMessage(\(event) got <<- event$data)
    ws$onError(\(event) got <<- "refused")
    ws$connect()
    run_until(\() !is.null(got))
    ws$close()
    got
  }
  expect_identical(connect("/x/socket/a"), "refused")
  expect_identical(opened, character())
  expect_identical(connect("/x/socket/a?user=ann"), "ann")
  expect_identical(opened, "ann a")
  pending <- getFromNamespace(".doorbell", "doorbell")$pending
  expect_length(ls(pending), 0)

  subscribed <- FALSE
  handle <- curl::new_handle()
  pool <- curl::new_pool()
  curl::curl_fetch_multi(
    local_url("/x/news?user=ann", s$getPort()),
    pool = pool,
    handle = handle
  )
  expect_true(run_until(\() {
    curl::multi_run(timeout = 0, poll = TRUE, pool = pool)
    news$subscribers() == 1L
  }))
  curl::multi_cancel(handle)
})

test_that("a package can answer with its own pages", {
  old <- .doorbell$pages
  withr::defer(.doorbell$pages <- old)
  checks <- list()
  own <- router() |> route_get("/script", "script")
  register_pages("/_own", own, function(handler, details) {
    function(req, params, state = NULL) {
      value <- handler(req, params, state)
      if (!identical(value, "live")) {
        return(value)
      }
      found <- details(req, params, state)
      checks <<- c(checks, list(found$check(req)))
      respond(paste("page for", found$context("user")))
    }
  })
  s <- local_app(
    router() |>
      add_context(user = \(req) req$header("x-user")) |>
      on_request(\(user) if (is.null(user)) respond("Who?", 401L)) |>
      route_get("/", \() "live") |>
      route_get("/plain", \(user) user) |>
      route_post("/", \() "live") |>
      route_get("/fixed", "live")
  )
  ann <- list(`X-User` = "Ann")
  expect_identical(ask(s, "/", headers = ann)$body, "page for Ann")
  expect_identical(checks, list(NULL))
  expect_identical(ask(s, "/plain", headers = ann)$body, "Ann")
  expect_identical(ask(s, "/", "POST", headers = ann)$body, "live")
  expect_identical(ask(s, "/fixed", headers = ann)$body, "live")
  expect_identical(ask(s, "/")$status, 401L)
  expect_identical(ask(s, "/_own/script")$body, "script")

  # A route without hooks lets every visitor in.
  open <- local_app(
    router() |> add_context(user = "Bo") |> route_get("/", \() "live")
  )
  expect_identical(ask(open, "/")$body, "page for Bo")
  expect_identical(checks, list(NULL, NULL))
})
