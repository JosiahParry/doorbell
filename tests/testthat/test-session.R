skip_if_not_installed("curl")

session_app <- function(...) {
  router() |>
    add_sessions(...) |>
    route_get("/", \(req) {
      if (length(req$session)) req$session else "empty"
    }) |>
    route_get("/in", \() {
      "in" |> set_session(user_id = 7L, name = "Zo\u00eb")
    }) |>
    route_get("/rename", \() "ok" |> set_session(name = NULL, tags = 1:2)) |>
    route_get("/swap", \() "ok" |> clear_session() |> set_session(a = "b")) |>
    route_get("/out", \() {
      promises::promise_resolve("out") |> clear_session()
    }) |>
    route_get("/large", \() "a" |> set_session(x = strrep("x", 5000)))
}

# A browser's cookie jar.
visit <- function(s, path, jar, headers = list()) {
  if (!is.null(jar$cookie)) {
    headers$Cookie <- paste0("doorbell_session=", jar$cookie)
  }
  r <- ask(s, path, headers = headers)
  jar$set <- r$headers$`set-cookie`
  if (!is.null(jar$set)) {
    value <- sub("^doorbell_session=([^;]*);.*", "\\1", jar$set)
    jar$cookie <- if (nzchar(value)) value
  }
  r
}

test_that("sessions store, change and forget values", {
  s <- local_app(session_app(key = strrep("k", 32)))
  jar <- new.env()
  expect_identical(visit(s, "/", jar)$body, "empty")
  expect_null(jar$set)
  visit(s, "/in", jar)
  expect_match(jar$set, "; Max-Age=604800; Path=/; HttpOnly; SameSite=Lax$")
  expect_no_match(jar$cookie, "user_id")
  expect_identical(
    visit(s, "/", jar)$body,
    "{\"user_id\":7,\"name\":\"Zo\u00eb\"}" |> enc2utf8() |> iconv("UTF-8", "")
  )
  visit(s, "/rename", jar)
  expect_identical(visit(s, "/", jar)$body, '{"user_id":7,"tags":[1,2]}')
  visit(s, "/swap", jar)
  expect_identical(visit(s, "/", jar)$body, '{"a":"b"}')
  visit(s, "/out", jar)
  expect_match(jar$set, "Max-Age=0")
  expect_identical(visit(s, "/", jar)$body, "empty")
})

test_that("a changed, foreign or expired cookie is an empty session", {
  s <- local_app(session_app(key = strrep("k", 32)))
  other <- local_app(session_app(key = strrep("o", 32)))
  brief <- local_app(session_app(key = strrep("k", 32), max_age = 0.5))
  jar <- new.env()
  visit(s, "/in", jar)
  good <- jar$cookie
  expect_match(visit(s, "/", jar)$body, "user_id")
  expect_identical(visit(other, "/", jar)$body, "empty")
  for (i in c(1, 20, 40)) {
    jar$cookie <- good
    substr(jar$cookie, i, i) <- if (substr(good, i, i) == "A") "B" else "A"
    expect_identical(visit(s, "/", jar)$body, "empty")
  }
  jar$cookie <- "%00"
  expect_identical(visit(s, "/", jar)$body, "empty")
  jar$cookie <- NULL
  visit(brief, "/in", jar)
  Sys.sleep(1.1)
  expect_identical(visit(brief, "/", jar)$body, "empty")
})

test_that("the cookie is Secure over HTTPS", {
  s <- local_app(session_app(key = strrep("k", 32)))
  jar <- new.env()
  visit(s, "/in", jar, list(`X-Forwarded-Proto` = "https"))
  expect_match(jar$set, "; Secure")
  always <- local_app(session_app(key = strrep("k", 32), secure = TRUE))
  visit(always, "/in", jar)
  expect_match(jar$set, "; Secure")
})

test_that("sessions report mistakes", {
  withr::local_envvar(DOORBELL_SESSION_KEY = NA)
  expect_message(add_sessions(router()), "to ensure sessions persist across")
  expect_snapshot(error = TRUE, {
    add_sessions(router(), key = "short")
    route_get(router(), "/", "a" |> set_session(a = 1))
    set_session("a", 1)
    nest_router(
      router(),
      "/x",
      router() |> add_sessions(key = strrep("k", 32))
    )
  })
  s <- local_app(router() |> route_get("/", \() "a" |> set_session(a = 1)))
  expect_message(r <- ask(s, "/"), "add_sessions")
  expect_identical(r$status, 500L)
  s <- local_app(session_app(key = strrep("k", 32)))
  expect_message(r <- ask(s, "/large"), "too large")
  expect_identical(r$status, 500L)
  expect_identical(nchar(create_session_key()), 64L)
  expect_false(create_session_key() == create_session_key())
})

test_that("req$session finds exact names only", {
  s <- local_app(
    router() |>
      add_sessions(create_session_key()) |>
      route_get("/theme", \() {
        response("ok") |> set_session(user_theme = "a")
      }) |>
      route_get("/user", \() response("ok") |> set_session(user = 7L)) |>
      route_get("/show", \(req) req$session) |>
      route_get(
        "/in",
        \() "secret",
        layers = list(\(req) {
          if (is.null(req$session$user)) redirect("/sign-in")
        })
      )
  )
  visit <- function(path, from) {
    cookie <- sub(";.*", "", ask(s, from)$headers$`set-cookie`)
    ask(s, path, headers = c(cookie = cookie))
  }
  expect_identical(visit("/in", "/theme")$status, 302L)
  expect_identical(visit("/in", "/user")$body, "secret")
  expect_identical(visit("/show", "/user")$body, "{\"user\":7}")
})
