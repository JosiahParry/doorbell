skip_if_not_installed("curl")

start_router <- function(app) {
  serve(app, port = 0, block = FALSE)
}

get <- function(s, path, ...) {
  fetch(local_url(path, s$getPort()), ...)
}

header <- function(r, name) {
  curl::parse_headers_list(r$headers)[[name]]
}

test_that("string, raw and response() bodies", {
  s <- start_router(
    router() |>
      route("GET", "/text", function(req) "hello") |>
      route("GET", "/raw", function(req) as.raw(1:3)) |>
      route("GET", "/full", function(req) {
        response("{}", status = 201L, content_type = "application/json")
      })
  )
  on.exit(s$stop())

  r <- get(s, "/text")
  expect_equal(r$status_code, 200)
  expect_identical(rawToChar(r$content), "hello")
  expect_match(header(r, "content-type"), "^text/plain")

  r <- get(s, "/raw")
  expect_identical(r$content, as.raw(1:3))
  expect_identical(header(r, "content-type"), "application/octet-stream")

  r <- get(s, "/full")
  expect_equal(r$status_code, 201)
  expect_identical(header(r, "content-type"), "application/json")
})

test_that("path parameters are decoded and passed to handlers", {
  s <- start_router(
    router() |>
      route("GET", "/users/{id}", function(req) req$params$id) |>
      route("GET", "/files/{*path}", function(req) req$params$path)
  )
  on.exit(s$stop())

  expect_identical(rawToChar(get(s, "/users/42")$content), "42")
  expect_identical(rawToChar(get(s, "/users/a%20b")$content), "a b")
  expect_identical(rawToChar(get(s, "/files/x/y/z.txt")$content), "x/y/z.txt")
})

test_that("a path parameter with a type is converted", {
  got <- NULL
  keep <- function(req) {
    got <<- req$params
    "ok"
  }
  s <- local_app(
    router() |>
      route_get("/int/{x:int}", keep) |>
      route_get("/dbl/{x:dbl}", keep) |>
      route_get("/chr/{x:chr}", keep) |>
      route_get("/rest/{*x:chr}", keep) |>
      route_get("/two/{a:int}/{b}", keep)
  )
  read <- function(path) {
    got <<- NULL
    status <- ask(s, path)$status
    if (status == 200L) got else status
  }
  expect_identical(read("/int/12"), list(x = 12L))
  expect_identical(read("/int/-3"), list(x = -3L))
  expect_identical(read("/int/007"), list(x = 7L))
  expect_identical(read("/int/%31"), list(x = 1L))
  expect_identical(read("/int/2147483647"), list(x = 2147483647L))
  expect_identical(read("/int/-2147483647"), list(x = -2147483647L))
  for (x in c("abc", "1.5", "+1", "1e3", "%201", "2147483648", "-2147483648")) {
    expect_identical(read(paste0("/int/", x)), 404L)
  }
  expect_identical(read("/dbl/12"), list(x = 12))
  expect_identical(read("/dbl/-1.5"), list(x = -1.5))
  expect_identical(read("/dbl/1e3"), list(x = 1000))
  for (x in c("abc", "NaN", "Inf", "-inf", "1e999", "+1")) {
    expect_identical(read(paste0("/dbl/", x)), 404L)
  }
  expect_identical(read("/chr/12"), list(x = "12"))
  expect_identical(read("/rest/1/2"), list(x = "1/2"))
  expect_identical(read("/two/1/2"), list(a = 1L, b = "2"))
  expect_identical(read("/two/x/2"), 404L)
})

test_that("a value of the wrong type doesn't match the route", {
  calls <- 0L
  users <- router() |> route_get("/{id:int}", \(req) list(id = req$params$id))
  s <- local_app(
    router() |>
      nest_router("/users", users) |>
      route_get("/fixed/{id:int}", "fixed") |>
      route_get("/both/{id:int}", "get") |>
      route_post("/both/{name}", "post") |>
      route_get(
        "/cached/{id:int}",
        \(req) {
          calls <<- calls + 1L
          req$params$id
        },
        cache = 60
      ) |>
      route_fallback(\(req) response("none", status = 404L))
  )
  expect_identical(ask(s, "/users/1")$body, "{\"id\":1}")
  expect_identical(ask(s, "/users/1", "HEAD")$status, 200L)
  expect_identical(ask(s, "/users/a", "HEAD")$status, 404L)
  expect_identical(ask(s, "/users/a")$body, "none")
  expect_identical(ask(s, "/users/1", "POST")$status, 405L)
  expect_identical(ask(s, "/users/a", "POST")$status, 404L)
  expect_identical(ask(s, "/fixed/1")$body, "fixed")
  expect_identical(ask(s, "/fixed/a")$status, 404L)
  expect_identical(ask(s, "/both/a", "POST")$body, "post")
  expect_identical(ask(s, "/both/a")$headers$allow, "POST")
  expect_identical(ask(s, "/cached/1")$body, "1")
  expect_identical(ask(s, "/cached/1")$body, "1")
  expect_identical(ask(s, "/cached/a")$status, 404L)
  expect_identical(calls, 1L)
})

test_that("a wrong type in a path is an error", {
  expect_snapshot(error = TRUE, {
    route_get(router(), "/users/{active:lgl}", "x")
    route_websocket(router(), "/rooms/{id:}", \(ws) NULL)
    route_get(router(), "/files/{*path:int}", "x")
    route_get(router(), "/{id:int}/{id}", "x")
    router() |>
      route_get("/a/{x:int}", "1") |>
      route_get("/a/{y}", "2") |>
      serve(port = 0, block = FALSE)
  })
})

test_that("404 and 405 are answered without R", {
  calls <- 0L
  s <- start_router(
    router() |>
      route("GET", "/thing", function(req) {
        calls <<- calls + 1L
        "ok"
      })
  )
  on.exit(s$stop())

  r <- get(s, "/nope")
  expect_equal(r$status_code, 404)

  h <- curl::new_handle(customrequest = "DELETE")
  r <- get(s, "/thing", handle = h)
  expect_equal(r$status_code, 405)
  expect_identical(header(r, "allow"), "GET, HEAD")
  expect_identical(calls, 0L)
})

test_that("fixed responses never reach R", {
  calls <- 0L
  s <- start_router(
    router() |>
      route("GET", "/health", "ok") |>
      route_fallback(function(req) {
        calls <<- calls + 1L
        "fallback"
      })
  )
  on.exit(s$stop())

  r <- get(s, "/health")
  expect_equal(r$status_code, 200)
  expect_identical(rawToChar(r$content), "ok")
  expect_identical(calls, 0L)

  r <- get(s, "/anything/else")
  expect_identical(rawToChar(r$content), "fallback")
  expect_identical(calls, 1L)
})

test_that("HEAD uses the GET route", {
  s <- start_router(router() |> route("GET", "/", function(req) "hello"))
  on.exit(s$stop())
  r <- get(s, "/", handle = curl::new_handle(nobody = TRUE))
  expect_equal(r$status_code, 200)
  expect_length(r$content, 0)
})

test_that("handler errors become 500s and promises resolve", {
  s <- start_router(
    router() |>
      route("GET", "/boom", function(req) stop("kaboom")) |>
      route("GET", "/later", function(req) {
        promises::promise(function(resolve, reject) {
          later::later(function() resolve("resolved"), 0.05)
        })
      })
  )
  on.exit(s$stop())

  r <- get(s, "/boom")
  expect_equal(r$status_code, 500)
  expect_no_match(rawToChar(r$content), "kaboom")

  r <- get(s, "/later")
  expect_identical(rawToChar(r$content), "resolved")
})

test_that("the request object is available to handlers", {
  s <- start_router(
    router() |>
      route("POST", "/echo", function(req) {
        paste(req$method(), req$header("x-test"), rawToChar(req$body_raw()))
      })
  )
  on.exit(s$stop())

  h <- curl::new_handle(postfields = "payload")
  curl::handle_setheaders(h, "X-Test" = "yes")
  r <- get(s, "/echo", handle = h)
  expect_identical(rawToChar(r$content), "POST yes payload")
})

test_that("static directories are served alongside routes", {
  s <- start_router(
    router() |>
      route_static("/static", test_path("apps/content")) |>
      route("GET", "/", function(req) "root")
  )
  on.exit(s$stop())

  r <- get(s, "/static/data.txt", gzip = FALSE)
  expect_equal(r$status_code, 200)
  expect_identical(rawToChar(get(s, "/")$content), "root")
})

test_that("invalid routes are rejected when serving", {
  expect_error(
    serve(
      router() |> route("GET", "/a/{x", function(req) "x"),
      port = 0,
      block = FALSE
    )
  )
})

test_that("request methods work from code defined outside doorbell", {
  # Handlers written by users live outside the package namespace, where
  # `req$...` only works if the S3 methods are registered.
  handler <- evalq(
    function(req) paste(req$method(), req$path()),
    new.env(parent = globalenv())
  )
  s <- serve(router() |> route("GET", "/who", handler), port = 0, block = FALSE)
  on.exit(s$stop())
  r <- fetch(local_url("/who", s$getPort()))
  expect_equal(r$status_code, 200)
  expect_identical(rawToChar(r$content), "GET /who")
})

# These clients read the answer only after they sent the whole body.
test_that("a client can finish sending a body that is too large", {
  withr::local_options(doorbell.max_body_bytes = 1000)
  s <- local_app(router() |> route_post("/", \(req) "ok"))
  send <- function(headers, body) {
    con <- socketConnection("127.0.0.1", s$getPort(), open = "r+b", timeout = 5)
    on.exit(close(con))
    head <- c("POST / HTTP/1.1", "Host: localhost", headers, "", "")
    writeBin(charToRaw(paste(head, collapse = "\r\n")), con)
    for (part in seq_len(80)) {
      writeBin(body, con)
    }
    readLines(con, 1)
  }
  part <- raw(1e5)
  refused <- "HTTP/1.1 413 Payload Too Large"
  expect_identical(send("Content-Length: 8000000", part), refused)
  chunk <- c(charToRaw("186a0\r\n"), part, charToRaw("\r\n"))
  expect_identical(send("Transfer-Encoding: chunked", chunk), refused)
})

test_that("bodies over doorbell.max_body_bytes get 413", {
  withr::local_options(doorbell.max_body_bytes = 1000)
  s <- serve(
    router() |>
      route("POST", "/up", function(req) as.character(req$body_length())),
    port = 0,
    block = FALSE
  )
  on.exit(s$stop(), add = TRUE)
  post <- function(n) {
    h <- curl::new_handle(postfields = strrep("x", n))
    fetch(local_url("/up", s$getPort()), handle = h)
  }
  ok <- post(500)
  expect_equal(ok$status_code, 200)
  expect_identical(rawToChar(ok$content), "500")
  expect_equal(post(5000)$status_code, 413)
})

test_that("nest_router() joins paths and prints", {
  inner <- router() |>
    route_get("/", \() "list") |>
    route_get("/{id}", \(req) req$params$id, cache = 5) |>
    route_static("/files", test_path("apps/content_1"))
  app <- router() |>
    route_get("/", "home") |>
    nest_router("/users/", inner) |>
    nest_router(
      "/",
      router() |> route(c("GET", "post"), "/both", \(req) req$method())
    )
  s <- local_app(app)
  expect_identical(ask(s, "/")$body, "home")
  expect_identical(ask(s, "/users")$body, "list")
  expect_identical(ask(s, "/users/9")$body, "9")
  expect_identical(ask(s, "/users/files/index.html")$status, 200L)
  expect_identical(ask(s, "/both")$body, "GET")
  expect_identical(ask(s, "/both", "POST")$body, "POST")
  app$static <- list()
  expect_snapshot(app)
})

test_that("a HEAD route elsewhere doesn't hide GET routes from HEAD", {
  s <- local_app(
    router() |> route("HEAD", "/a", \() NULL) |> route_get("/b", \() "b")
  )
  expect_identical(ask(s, "/b", "HEAD")$status, 200L)
})

test_that("a fallback doesn't hide 405 responses", {
  s <- local_app(
    router() |>
      route_get("/a", "a") |>
      route_fallback(\(req) response(req$path(), 404L))
  )
  expect_identical(ask(s, "/a", "DELETE")$status, 405L)
  expect_identical(ask(s, "/b")$body, "/b")
})

test_that("files at / leave other paths and methods to the routes", {
  s <- local_app(
    router() |>
      route_static("/", test_path("apps/content")) |>
      route_get("/api", "api") |>
      route_post("/index.html", \() "posted")
  )
  expect_match(ask(s, "/")$body, "index file")
  expect_identical(ask(s, "/api")$body, "api")
  expect_identical(ask(s, "/index.html", "POST", body = "x")$body, "posted")
  expect_identical(ask(s, "/nope")$status, 404L)
})

test_that("allow_cors() answers preflight requests", {
  calls <- 0
  s <- local_app(
    router() |>
      route_put("/a", \() {
        calls <<- calls + 1
        "a"
      }) |>
      allow_cors("https://a.example", credentials = TRUE, expose = "X-Total")
  )
  r <- ask(
    s,
    "/a",
    "OPTIONS",
    list(
      Origin = "https://a.example",
      `Access-Control-Request-Method` = "PUT",
      `Access-Control-Request-Headers` = "x-token"
    )
  )
  expect_identical(r$status, 200L)
  expect_identical(
    r$headers$`access-control-allow-origin`,
    "https://a.example"
  )
  expect_identical(r$headers$`access-control-allow-methods`, "PUT")
  expect_identical(r$headers$`access-control-allow-headers`, "x-token")
  expect_identical(calls, 0)
  r <- ask(s, "/a", "PUT", list(Origin = "https://b.example"))
  expect_null(r$headers$`access-control-allow-origin`)
  expect_snapshot(allow_cors(router(), credentials = TRUE), error = TRUE)
})

test_that("a stream can read the request body", {
  s <- local_app(
    router() |>
      route_post("/", \(req) {
        stream_response(\(stream) {
          stream$send(req$body_raw())
          stream$close()
        })
      })
  )
  expect_identical(ask(s, "/", "POST", body = "echo")$body, "echo")
})

test_that("R skips a read whose client has left, but not a write", {
  calls <- character()
  s <- local_app(
    router() |>
      route(c("GET", "POST"), "/", \(req) {
        calls <<- c(calls, req$method())
        "ok"
      })
  )
  leave <- function(method) {
    con <- socketConnection("127.0.0.1", s$getPort(), open = "wb")
    writeLines(
      c(
        paste(method, "/ HTTP/1.1"),
        "Host: x",
        "Content-Length: 0",
        ""
      ),
      con,
      sep = "\r\n"
    )
    flush(con)
    Sys.sleep(0.1)
    close(con)
    Sys.sleep(0.1)
  }
  leave("GET")
  leave("POST")
  run_until(\() length(calls) > 0)
  expect_identical(calls, "POST")
})

test_that("a route that can't be added says why", {
  start <- \(app) serve(app, port = 0, block = FALSE)
  expect_snapshot(
    error = TRUE,
    {
      start(router() |> route_get("/a", "1") |> route_get("/a", "2"))
      start(router() |> route_get("/a/{x}", "1") |> route_get("/a/{y}", "2"))
      start(router() |> route_get("/a/{x", "1"))
      start(router() |> route_get("/a/{*x}/b", "1"))
      start(router() |> route_get("/{x}{y}", "1"))
      start(router() |> route("GE T", "/", "1"))
      route_static(router(), "/", "no-such-directory")
    },
    transform = \(x) sub("(working directory is ).*", "\\1<wd>.", x)
  )
  expect_snapshot(. <- route_get(router(), "/users/<id>", "a"))
})

test_that("serve() says what to do about a port in use", {
  s <- local_app(router())
  port <- s$getPort()
  expect_snapshot(
    error = TRUE,
    serve(router(), port = port, block = FALSE),
    transform = \(x) {
      x <- gsub(port, "<port>", x, fixed = TRUE)
      sub("(x|\u2716) .*in use.*|(x|\u2716) Only one usage.*", "x <reason>", x)
    }
  )
})

test_that("a router prints its layers and settings", {
  app <- router() |>
    add_sessions(key = strrep("k", 32)) |>
    add_state(db = 1) |>
    allow_cors("https://example.com") |>
    set_error_handler(\() "sorry") |>
    route_get("/a", \() 1, layers = list(\() NULL)) |>
    route("PROPFIND", "/b", \() 1) |>
    route_fallback(\() "?")
  expect_snapshot(app)
})
