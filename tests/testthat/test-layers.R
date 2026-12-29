skip_if_not_installed("curl")

soon <- function(value) {
  promises::promise(\(resolve, reject) later::later(\() resolve(value), 0.02))
}

test_that("layers run in order, then the handler", {
  seen <- character()
  note <- function(x, value = NULL) {
    force(x)
    function() {
      seen <<- c(seen, x)
      value
    }
  }
  later <- \() {
    promises::then(soon(1), \(x) {
      seen <<- c(seen, "later")
      NULL
    })
  }
  layers <- list(note("1"), note("2"), later, note("3"))
  s <- local_app(
    router() |>
      route_get("/", \() note("handler", "ok")(), layers = layers) |>
      route_get("/fixed", "fixed", layers = layers) |>
      route_get("/none", \() "none")
  )
  expect_identical(ask(s, "/")$body, "ok")
  expect_identical(seen, c("1", "2", "later", "3", "handler"))
  seen <- character()
  expect_identical(ask(s, "/fixed")$body, "fixed")
  expect_identical(seen, c("1", "2", "later", "3"))
  seen <- character()
  expect_identical(ask(s, "/none")$body, "none")
  expect_identical(seen, character())
})

test_that("a layer can stop the request", {
  calls <- 0
  handler <- function() {
    calls <<- calls + 1
    "secret"
  }
  add <- function(app, path, layer) {
    route_get(app, path, handler, layers = list(layer))
  }
  s <- local_app(
    router() |>
      add_sessions(create_session_key()) |>
      add("/return", \(req, state) response("no", 401L)) |>
      add("/redirect", \() redirect("/in") |> clear_session()) |>
      add("/promise", \() soon(response("no", 403L))) |>
      add("/abort", \() abort_request(404L)) |>
      add("/reject", \() soon(1) |> promises::then(\(x) abort_request(409L))) |>
      add("/fail", \() stop("layer failed"))
  )
  expect_identical(ask(s, "/return")$status, 401L)
  r <- ask(s, "/redirect")
  expect_identical(r$headers$location, "/in")
  expect_match(r$headers$`set-cookie`, "Max-Age=0")
  expect_identical(ask(s, "/promise")$status, 403L)
  expect_identical(ask(s, "/abort")$status, 404L)
  expect_identical(ask(s, "/reject")$status, 409L)
  expect_message(r <- ask(s, "/fail"), "layer failed")
  expect_identical(r$status, 500L)
  expect_identical(calls, 0)
})

test_that("layers and the handler share the request", {
  reads <- 0
  s <- local_app(
    router() |>
      register_content_type("text/count", deserialize = \(bytes) {
        reads <<- reads + 1
        length(bytes)
      }) |>
      route_post(
        "/{id}",
        \(req) paste(req$params$id, req$body),
        layers = list(
          \(req) if (req$body > 5) abort_request(413L)
        )
      )
  )
  send <- \(body) ask(s, "/a", "POST", c("content-type" = "text/count"), body)
  expect_identical(send("abc")$body, "a 3")
  expect_identical(reads, 1)
  expect_identical(send("abcdef")$status, 413L)
})

test_that("add_state() reaches routes, and an inner router's values win", {
  show <- \(state) paste(state$name, state$both, state$missing)
  inner <- router() |> add_state(name = "inner") |> route_get("/", show)
  s <- local_app(
    router() |>
      add_state(name = "none", both = 1) |>
      add_state(name = "outer", fun = length) |>
      nest_router("/in", router() |> nest_router("/deep", inner)) |>
      route_get("/", show) |>
      route_get("/fun", \(state) state$fun(1:3)) |>
      route_fallback(show)
  )
  expect_identical(ask(s, "/")$body, "outer 1 ")
  expect_identical(ask(s, "/in/deep")$body, "inner 1 ")
  expect_identical(ask(s, "/fun")$body, "3")
  expect_identical(ask(s, "/nope")$body, "outer 1 ")
})

test_that("set_error_handler() replaces the default error response", {
  inner <- router() |>
    route_get("/a", \() stop("inner")) |>
    set_error_handler(\(error) response(conditionMessage(error), 502L))
  s <- local_app(
    router() |>
      add_state(app = "shop") |>
      nest_router("/in", inner) |>
      route_get("/b/{id}", \() stop("outer")) |>
      route_get("/c", \() abort_request(418L)) |>
      route_get("/d/{id}", \() promises::promise_reject("later")) |>
      route_get("/e/{id}", "x", layers = list(\() stop("layer"))) |>
      set_error_handler(\(error, req, state) {
        list(conditionMessage(error), req$params$id, state$app)
      })
  )
  expect_identical(ask(s, "/in/a")$status, 502L)
  expect_identical(ask(s, "/in/a")$body, "inner")
  expect_identical(ask(s, "/b/1")$body, '["outer","1","shop"]')
  expect_identical(ask(s, "/c")$status, 418L)
  expect_identical(ask(s, "/d/2")$body, '["later","2","shop"]')
  expect_identical(ask(s, "/e/3")$body, '["layer","3","shop"]')
})

test_that("a failing error handler gives a plain 500", {
  fail <- function(handler) {
    s <- local_app(
      router() |>
        route_get("/", \() stop("first")) |>
        set_error_handler(handler)
    )
    log <- capture_messages(r <- ask(s, "/"))
    list(r$status, r$body, paste(log, collapse = ""))
  }
  plain <- "500 Internal Server Error\n"
  r <- fail(\() stop("second"))
  expect_identical(r[1:2], list(500L, plain))
  expect_match(r[[3]], "first.*also failed.*second")
  r <- fail(\() promises::promise_reject("second"))
  expect_identical(r[1:2], list(500L, plain))
  expect_match(r[[3]], "first.*also failed.*second")
  r <- fail(\() mean)
  expect_identical(r[1:2], list(500L, plain))
  r <- fail(\() response(1, content_type = "a/b"))
  expect_identical(r[1:2], list(500L, plain))
  r <- fail(\() abort_request(503L))
  expect_identical(r[[1]], 503L)
})

test_that("routers refuse what can't work", {
  expect_snapshot(error = TRUE, {
    add_state(router(), 1)
    route_get(router(), "/", "a", layers = \() 1)
    route_get(router(), "/", "a", layers = list("b"))
    route_get(router(), "/", \() "a", layers = list(\() 1), cache = 5)
    route_get(router(), "/a/{id}/b/{id}", \() 1)
    nest_router(router(), "/a/{id}", router() |> route_get("/{id}", \() 1))
    nest_router(router(), "/x", router() |> allow_cors())
    set_error_handler(router(), "a")
    router() |>
      route_get("/", \() 1) |>
      set_error_handler(\(what) 1) |>
      serve(port = 0, block = FALSE)
  })
})

test_that("req$session says why there is none", {
  s <- local_app(
    router() |>
      add_sessions(create_session_key()) |>
      route_get("/cached", \(req) req$session, cache = 5)
  )
  expect_message(r <- ask(s, "/cached"), "cached route")
  expect_identical(r$status, 500L)
  s <- local_app(router() |> route_get("/", \(req) req$session))
  expect_message(r <- ask(s, "/"), "add_sessions")
  expect_identical(r$status, 500L)
})

test_that("requests that wait at the same time stay apart", {
  s <- local_app(
    router() |>
      route_get("/ok/{id}", \(req) {
        soon(1) |> promises::then(\(x) paste(req$params$id, req$query$q))
      }) |>
      route_get("/bad/{id}", \(req) {
        soon(1) |> promises::then(\(x) stop("failed"))
      }) |>
      route_get("/now/{id}", \(req) req$params$id) |>
      route_get("/layer/{id}", layers = list(\() soon(NULL)), \(req) {
        soon(1) |> promises::then(\(x) paste("layer", req$params$id))
      }) |>
      route_get("/error/{id}", \() stop("failed")) |>
      set_error_handler(\(req) {
        soon(1) |>
          promises::then(\(x) paste(c("error", req$params$id, req$query$q)))
      })
  )
  paths <- c(rbind(
    paste0("/ok/", 1:8, "?q=a", 1:8),
    paste0("/bad/", 1:8, "?q=b", 1:8),
    paste0("/now/", 1:8)
  ))
  paths <- c(paths, paste0("/layer/", 1:8), paste0("/error/", 1:8))
  pool <- curl::new_pool(host_con = 100)
  answers <- lapply(paths, \(path) {
    curl_fetch_async(local_url(path, s$getPort()), pool = pool)
  })
  # R is busy while they arrive, so it gets several at once.
  for (i in 1:5) {
    curl::multi_run(timeout = 0, pool = pool)
    Sys.sleep(0.05)
  }
  got <- extract(promises::promise_all(.list = answers))
  expect_identical(
    vapply(got, \(r) rawToChar(r$content), ""),
    c(
      rbind(paste0(1:8, " a", 1:8), paste0("error\n", 1:8, "\nb", 1:8), 1:8),
      paste("layer", 1:8),
      paste0("error\n", 1:8)
    )
  )
})

test_that("layers refuse event channels and WebSockets", {
  skip_if_not_installed("websocket")
  news <- event_channel()
  opened <- character()
  check <- \(req) if (is.null(req$query$user)) soon(response("Who?", 401L))
  s <- local_app(
    router() |>
      route_get("/news", news, layers = list(check)) |>
      route_websocket("/socket/{room}", layers = list(check), \(ws, req) {
        opened <<- c(opened, paste(req$query$user, req$params$room))
        ws$send(req$query$user)
      })
  )
  expect_identical(ask(s, "/news")$status, 401L)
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
  expect_identical(connect("/socket/a"), "refused")
  expect_identical(opened, character())
  expect_identical(connect("/socket/a?user=ann"), "ann")
  expect_identical(opened, "ann a")

  handle <- curl::new_handle()
  pool <- curl::new_pool()
  curl::curl_fetch_multi(
    local_url("/news?user=ann", s$getPort()),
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
  page <- NULL
  check <- NULL
  verdict <- NULL
  own <- router() |>
    route_get("/script", "script") |>
    route_get("/again", \(req) {
      verdict <<- check(req, page)
      "checked"
    })
  register_pages("/_own", own, function(handler, route) {
    function(req) {
      value <- handler(req)
      if (!identical(value, "live")) {
        return(value)
      }
      page <<- req
      check <<- route$check
      response(paste("page for", route$state$app))
    }
  })
  s <- local_app(
    router() |>
      add_state(app = "shop") |>
      route_get(
        "/u/{name}",
        \() "live",
        layers = list(\(req) {
          if (!identical(req$header("x-user"), req$params$name)) {
            abort_request(401L, paste(req$path(), req$query$a))
          }
        })
      ) |>
      route_get("/plain", \(req) req$header("x-user")) |>
      route_post("/", \() "live") |>
      route_get("/fixed", "live")
  )
  ann <- list(`X-User` = "Ann")
  expect_identical(ask(s, "/u/Ann?a=1", headers = ann)$body, "page for shop")
  ask(s, "/_own/again", headers = ann)
  expect_null(verdict)
  ask(s, "/_own/again", headers = list(`X-User` = "Bo"))
  expect_identical(verdict$status, 401L)
  expect_identical(verdict$body, "/u/Ann 1")
  expect_identical(ask(s, "/plain", headers = ann)$body, "Ann")
  expect_identical(ask(s, "/", "POST")$body, "live")
  expect_identical(ask(s, "/fixed")$body, "live")
  expect_identical(ask(s, "/u/Ann")$status, 401L)
  expect_identical(ask(s, "/_own/script")$body, "script")
})

test_that("nest_router() puts layers in front of every route", {
  seen <- character()
  note <- function(name) {
    force(name)
    \(req) {
      seen <<- c(seen, name)
      NULL
    }
  }
  check <- \(req) if (is.null(req$header("x-token"))) abort_request(401L)
  inner <- router() |>
    route_get("/own", \() "own", layers = list(note("route"))) |>
    route_get("/fixed", "fixed") |>
    route_get("/events", event_channel()) |>
    route_websocket("/socket", \(ws) NULL)
  s <- local_app(
    router() |>
      nest_router("/in", inner, layers = list(check, note("group"))) |>
      route_get("/", \() "open")
  )
  expect_identical(ask(s, "/")$body, "open")
  socket <- c(
    connection = "upgrade",
    upgrade = "websocket",
    "sec-websocket-version" = "13",
    "sec-websocket-key" = "dGhlIHNhbXBsZSBub25jZQ=="
  )
  expect_identical(ask(s, "/in/own")$status, 401L)
  expect_identical(ask(s, "/in/fixed")$status, 401L)
  expect_identical(ask(s, "/in/events")$status, 401L)
  expect_identical(ask(s, "/in/socket", headers = socket)$status, 401L)
  expect_identical(seen, character())
  token <- c("x-token" = "a")
  expect_identical(ask(s, "/in/own", headers = token)$body, "own")
  expect_identical(seen, c("group", "route"))
  expect_identical(ask(s, "/in/fixed", headers = token)$body, "fixed")
})

test_that("nest_router() refuses layers for what doorbell sends without R", {
  layers <- list(\() NULL)
  cached <- router() |> route_get("/slow", \() 1, cache = 5)
  files <- router() |> route_static("/files", tempdir())
  nest <- \(other) nest_router(router(), "/in", other, layers = layers)
  expect_error(nest(cached), "/slow")
  expect_error(nest(files), "/files")
})

test_that("a layer returns NULL or a response", {
  add <- function(app, path, layer) {
    route_get(app, path, \() "secret", layers = list(layer))
  }
  s <- local_app(
    router() |>
      add("/text", \() "Unauthorized") |>
      add("/false", \() FALSE) |>
      add("/list", \() list(error = "Unauthorized")) |>
      add("/promise", \() soon("Unauthorized"))
  )
  for (path in c("/text", "/false", "/list", "/promise")) {
    expect_message(
      r <- ask(s, path),
      "must return `NULL` or a `response()`",
      fixed = TRUE
    )
    expect_identical(r$status, 500L)
  }
})

test_that("layers can pass values on in req", {
  s <- local_app(
    router() |>
      route_get(
        "/",
        \(req) req$user,
        layers = list(
          function(req) {
            req$user <- req$query$user
            NULL
          },
          function(req) {
            if (is.null(req$user)) response("Who?", 401L)
          }
        )
      )
  )
  expect_identical(ask(s, "/?user=ann")$body, "ann")
  expect_identical(ask(s, "/")$status, 401L)
})

test_that("add_layer() applies to what is below it", {
  seen <- character()
  note <- function(x) {
    force(x)
    function() {
      seen <<- c(seen, x)
      NULL
    }
  }
  inner <- router() |>
    route_get("/open", \() "a") |>
    add_layer(note("inner")) |>
    route_get("/", \() "a")
  app <- router() |>
    route_static("/files", test_path("apps/content")) |>
    route_get("/cached", \() "a", cache = 60) |>
    route_get("/above", \() "a") |>
    add_layer(note("1")) |>
    route_get("/one", \() "a") |>
    route_get("/fixed", "a") |>
    add_openapi("Layers", page = NULL) |>
    add_layer(note("2")) |>
    route_get("/two", \() "a", layers = list(note("own"))) |>
    nest_router("/inner", inner, layers = list(note("nest"))) |>
    route_get("/after", \() "a") |>
    route_fallback(\() "none")
  s <- local_app(app)
  ran <- function(path) {
    seen <<- character()
    ask(s, path)
    seen
  }
  expect_identical(ran("/above"), character())
  expect_identical(ran("/one"), "1")
  expect_identical(ran("/fixed"), "1")
  expect_identical(ran("/openapi.json"), "1")
  expect_identical(ran("/two"), c("1", "2", "own"))
  expect_identical(ran("/inner/open"), c("1", "2", "nest"))
  expect_identical(ran("/inner"), c("1", "2", "nest", "inner"))
  expect_identical(ran("/after"), c("1", "2"))
  expect_identical(ran("/unknown"), c("1", "2"))
  expect_output(print(app), "any other path  # fallback, 2 layers")
})

test_that("add_layer() can stop requests, WebSockets and tools", {
  s <- local_app(
    router() |>
      add_layer(\() abort_request(401L)) |>
      route_get("/", \() "secret") |>
      route_websocket("/ws", \(ws) NULL) |>
      route_fallback(\() "secret") |>
      add_mcp("Locked")
  )
  expect_identical(ask(s, "/")$status, 401L)
  expect_identical(ask(s, "/unknown")$status, 401L)
  expect_identical(ask(s, "/mcp", method = "POST", body = "{}")$status, 401L)
  upgrade <- list(
    Connection = "Upgrade",
    Upgrade = "websocket",
    `Sec-WebSocket-Version` = "13",
    `Sec-WebSocket-Key` = "dGhlIHNhbXBsZSBub25jZQ=="
  )
  expect_identical(ask(s, "/ws", headers = upgrade)$status, 401L)
})

test_that("add_layer() refuses what R never sees", {
  app <- router() |> add_layer(\() NULL)
  cached <- router() |> route_get("/cached", \() "a", cache = 60)
  expect_snapshot(error = TRUE, {
    route_static(app, "/files", ".")
    route_get(app, "/cached", \() "a", cache = 60)
    nest_router(app, "/inner", cached)
    add_layer(app, "text")
  })
})
