skip_if_not_installed("curl")

# Run an example up to its last line, which starts the server.
load_example <- function(name, test = parent.frame()) {
  file <- system.file("examples", paste0(name, ".R"), package = "doorbell")
  code <- parse(file, keep.source = TRUE)
  # An example can limit the size of a body.
  withr::local_options(
    doorbell.max_body_bytes = getOption("doorbell.max_body_bytes"),
    .local_envir = test
  )
  withr::local_dir(dirname(file))
  env <- new.env(parent = globalenv())
  for (line in code[-length(code)]) {
    eval(line, env)
  }
  env$app
}

test_that("api.R adds, finishes and deletes tasks", {
  s <- local_app(load_example("api"))
  json <- c("content-type" = "application/json")
  added <- ask(s, "/tasks", "POST", json, "{\"title\":\"Tea\"}")
  expect_identical(added$status, 201L)
  expect_identical(added$headers$location, "/tasks/1")
  expect_match(ask(s, "/tasks/1", "PATCH")$body, "\"done\":true")
  expect_identical(ask(s, "/tasks?open=true")$body, "[]")
  expect_identical(ask(s, "/tasks/1", "DELETE")$status, 204L)
  expect_identical(ask(s, "/tasks/1")$status, 404L)
  expect_identical(ask(s, "/tasks", "POST", json, "{}")$status, 422L)
  for (i in 2:11) {
    ask(s, "/tasks", "POST", json, "{\"title\":\"Tea\"}")
  }
  expect_identical(yyjsonr::read_json_str(ask(s, "/tasks")$body)$id, 2:11)
})

test_that("chat.R serves the page and accepts messages", {
  s <- local_app(load_example("chat"))
  expect_match(ask(s, "/")$body, "EventSource")
  form <- c("content-type" = "application/x-www-form-urlencoded")
  expect_identical(ask(s, "/messages", "POST", form, "text=hi")$status, 204L)
  expect_identical(ask(s, "/messages", "POST", form, "a=1")$status, 400L)
  two <- "text=a&text=b"
  expect_identical(ask(s, "/messages", "POST", form, two)$status, 400L)
})

test_that("stream.R sends every row", {
  s <- local_app(load_example("stream"))
  rows <- strsplit(ask(s, "/rows")$body, "\n")[[1]]
  expect_length(rows, 1e5)
  expect_identical(rows[[1e5]], "{\"row\":100000}")
})

test_that("sign-in.R lets members in", {
  skip_if_not_installed("sodium")
  skip_if_not_installed("RSQLite")
  skip_if_not_installed("basecoat", "0.1.0")
  withr::local_envvar(DOORBELL_SESSION_KEY = create_session_key())
  s <- local_app(load_example("sign-in"))
  form <- c("content-type" = "application/x-www-form-urlencoded")
  sign_in <- function(password) {
    body <- paste0("email=ann%40example.com&password=", password)
    ask(s, "/sign-in", "POST", form, body)
  }
  expect_match(ask(s, "/sign-in")$body, "<form")
  expect_identical(ask(s, "/")$headers$location, "/sign-in")
  r <- sign_in("rose")
  expect_identical(r$headers$location, "/sign-in?wrong=1")
  expect_null(r$headers$`set-cookie`)
  json <- c("content-type" = "application/json")
  expect_identical(ask(s, "/sign-in", "POST", json, "[1]")$status, 422L)
  r <- sign_in("tulip")
  expect_identical(r$headers$location, "/")
  cookie <- c(cookie = sub(";.*", "", r$headers$`set-cookie`))
  for (path in c("/", "/profile")) {
    page <- ask(s, path, headers = cookie)$body
    expect_match(page, "Ann Meadows")
    # The wrong password and the right one, and none since.
    expect_match(page, "lookups:\\s+2")
  }
  r <- ask(s, "/sign-out", "POST", cookie)
  expect_match(r$headers$`set-cookie`, "Max-Age=0")
})

test_that("layers.R checks the token", {
  s <- local_app(load_example("layers"))
  expect_identical(ask(s, "/health")$body, "ok")
  suppressMessages({
    expect_identical(ask(s, "/admin/cars")$status, 401L)
    token <- c(authorization = "Bearer secret")
    expect_identical(ask(s, "/admin/cars", headers = token)$status, 200L)
  })
})

# The tests don't declare mirai, which only the examples use.
stop_daemons <- \() getExportedValue("mirai", "daemons")(0)

json <- c("content-type" = "application/json")
form <- c("content-type" = "application/x-www-form-urlencoded")

test_that("predict.R predicts and refuses input that isn't numbers", {
  s <- local_app(load_example("predict"))
  predict <- \(body) ask(s, "/predict", "POST", json, body)
  one <- yyjsonr::read_json_str(predict("{\"wt\":2.6,\"hp\":110}")$body)
  expect_equal(one$mpg, 23.65, tolerance = 0.001)
  two <- predict("[{\"wt\":2.6,\"hp\":110},{\"wt\":3,\"hp\":90}]")$body
  expect_identical(nrow(yyjsonr::read_json_str(two)), 2L)
  bad <- c(
    "[]",
    "5",
    "{\"wt\":\"a\",\"hp\":1}",
    "[{\"wt\":1},{\"hp\":2}]",
    "{\"wt\":[1,2],\"hp\":[1]}",
    "{\"wt\":[[1,2],[3,4]],\"hp\":[[1,2],[3,4]]}"
  )
  for (body in bad) {
    expect_identical(predict(body)$status, 422L)
  }
  expect_match(ask(s, "/model")$body, "mpg ~ wt")
})

test_that("crud.R adds, changes, and deletes a plant", {
  skip_if_not_installed("RSQLite")
  skip_if_not_installed("basecoat", "0.1.0")
  s <- local_app(load_example("crud"))
  post <- \(path, body = "", headers = form) {
    ask(s, path, "POST", headers, body)
  }
  expect_match(ask(s, "/")$body, "Monstera")
  added <- post("/plants", "name=%3Cb%3EIvy&room=Hall&water_days=4")
  expect_identical(added$status, 303L)
  expect_match(ask(s, "/")$body, "&lt;b&gt;Ivy")
  post("/plants/4", "name=Basil&room=Hall&water_days=4")
  expect_match(ask(s, "/plants/4")$body, "Basil")
  for (body in c("name=&room=a&water_days=1", "name=a&room=a&water_days=x")) {
    expect_identical(post("/plants", body)$status, 422L)
  }
  other_site <- c(form, "sec-fetch-site" = "cross-site")
  expect_identical(post("/plants/4/delete", headers = other_site)$status, 403L)
  expect_identical(post("/plants/4/delete")$status, 303L)
  expect_identical(ask(s, "/plants/4")$status, 404L)
})

test_that("upload.R describes a CSV file", {
  skip_if_not_installed("basecoat", "0.1.0")
  s <- local_app(load_example("upload"))
  expect_match(ask(s, "/")$body, "multipart/form-data")
  example <- ask(s, "/airquality.csv")
  expect_match(example$headers$`content-disposition`, "attachment")
  upload <- function(content) {
    body <- paste0(
      "--x\r\ncontent-disposition: form-data; name=\"file\"; ",
      "filename=\"a.csv\"\r\n\r\n",
      content,
      "\r\n--x--\r\n"
    )
    headers <- c("content-type" = "multipart/form-data; boundary=x")
    ask(s, "/", "POST", headers, body)
  }
  page <- upload(example$body)$body
  expect_match(page, "153 rows, 6 columns")
  expect_match(page, "median 31.5")
  expect_match(upload("<b>x</b>,y\n1,2\n")$body, "&lt;b&gt;x")
  expect_identical(upload("")$status, 422L)
  expect_identical(upload("a,b\n")$status, 422L)
  expect_identical(upload(strrep("a", 11 * 1024^2))$status, 413L)
})

test_that("plot.R draws PNG and SVG", {
  skip_if_not_installed("ggplot2")
  skip_if_not_installed("svglite")
  skip_if_not_installed("basecoat", "0.1.0")
  s <- local_app(load_example("plot"))
  expect_match(
    ask(s, "/?cut=Very%20Good")$body,
    "/plot.png?cut=Very%20Good",
    fixed = TRUE
  )
  svg <- ask(s, "/plot.svg")
  expect_identical(svg$headers$`content-type`, "image/svg+xml")
  expect_match(svg$body, "<svg")
  png <- fetch(local_url("/plot.png", s$getPort()))
  expect_identical(rawToChar(png$content[2:4]), "PNG")
  expect_identical(ask(s, "/plot.png?cut=x")$status, 400L)
})

test_that("mirai.R computes in another process", {
  skip_on_cran()
  skip_if_not_installed("mirai")
  withr::defer(stop_daemons())
  s <- local_app(load_example("mirai"))
  result <- yyjsonr::read_json_str(ask(s, "/bootstrap?times=20")$body)
  expect_lt(result$slope, 0)
  expect_identical(ask(s, "/bootstrap?times=x")$status, 400L)
})

test_that("jobs.R reports the progress of a job", {
  skip_on_cran()
  skip_if_not_installed("mirai")
  skip_if_not_installed("basecoat", "0.1.0")
  withr::defer(stop_daemons())
  app <- load_example("jobs")
  env <- environment(app$routes[[1]]$handler)
  env$run_batch <- \(batch, points) batch
  s <- local_app(app)
  expect_identical(ask(s, "/jobs", "POST")$status, 204L)
  expect_true(run_until(\() length(env$jobs[[1]]$results) == 10))
  expect_match(ask(s, "/")$body, "Pi is about 5.5")
})

test_that("webhook.R checks the signature", {
  skip_if_not_installed("openssl")
  withr::local_envvar(WEBHOOK_SECRET = "tulip")
  app <- load_example("webhook")
  s <- local_app(app)
  send <- function(body, signed = body, key = "tulip") {
    hash <- paste(openssl::sha256(charToRaw(signed), key = key), collapse = "")
    signature <- c("x-hub-signature-256" = paste0("sha256=", hash))
    ask(s, "/webhook", "POST", c(json, signature), body)
  }
  body <- "{\"repository\":{\"name\":\"doorbell\"}}"
  expect_message(expect_identical(send(body)$status, 202L), "doorbell")
  env <- environment(app$routes[[1]]$handler)
  env$rebuild_site <- \(repository) stop("no disk space")
  expect_message(send(body), "no disk space")
  expect_identical(send(body, key = "rose")$status, 401L)
  expect_identical(send(body, signed = "{}")$status, 401L)
  expect_identical(send("{}")$status, 422L)
  expect_identical(ask(s, "/webhook", "POST", json, body)$status, 401L)
})

test_that("api-keys.R lets the owner of a key in", {
  skip_if_not_installed("RSQLite")
  skip_if_not_installed("openssl")
  expect_message(app <- load_example("api-keys"), "Ann's key: key_")
  key <- environment(app$routes[[2]]$handler)$create_key(app$state$db, "ben")
  s <- local_app(app)
  mine <- c(authorization = paste("Bearer", key))
  expect_identical(ask(s, "/me", headers = mine)$body, "{\"owner\":\"ben\"}")
  expect_identical(ask(s, "/cars")$status, 401L)
  wrong <- c(authorization = "Bearer key_1")
  expect_identical(ask(s, "/me", headers = wrong)$status, 401L)
  expect_identical(ask(s, "/keys", "DELETE", mine)$status, 204L)
  expect_identical(ask(s, "/me", headers = mine)$status, 401L)
})

test_that("rate-limit.R refuses the eleventh request", {
  s <- local_app(load_example("rate-limit"))
  status <- vapply(1:11, \(i) ask(s, "/simulate")$status, 0L)
  expect_identical(status, rep(c(200L, 429L), c(10, 1)))
  expect_match(ask(s, "/simulate")$headers$`retry-after`, "^[0-9]+$")
  expect_identical(ask(s, "/health")$status, 200L)
})

test_that("errors.R hides the message from the client", {
  skip_if_not_installed("basecoat", "0.1.0")
  s <- local_app(load_example("errors"))
  browser <- c(accept = "text/html")
  expect_message(page <- ask(s, "/report", headers = browser), "db.internal")
  expect_message(data <- ask(s, "/report"), "db.internal")
  expect_identical(c(page$status, data$status), c(500L, 500L))
  expect_match(page$body, "<h1")
  expect_match(data$body, "^\\{\"error\"")
  expect_no_match(paste(page$body, data$body), "db.internal")
  expect_identical(ask(s, "/nope")$status, 404L)
})

test_that("proxy.R calls another API", {
  skip_if_not_installed("httr2")
  weather <- list(current = list(temperature_2m = 12, wind_speed_10m = 5))
  other <- local_app(
    router() |>
      route_get("/ok", \(req) weather) |>
      route_get("/down", \() response("no", 500L))
  )
  answer <- function(path) {
    withr::local_envvar(WEATHER_URL = paste0(other$url(), path))
    s <- local_app(load_example("proxy"))
    ask(s, "/weather/london")
  }
  expect_identical(answer("/ok")$body, "{\"celsius\":12.0,\"wind_kmh\":5.0}")
  expect_message(down <- answer("/down"), "HTTP 500")
  expect_identical(down$status, 502L)
  expect_identical(
    ask(local_app(load_example("proxy")), "/weather/x")$status,
    404L
  )
})

test_that("dashboard.R sends the last minute to a page", {
  skip_if_not_installed("basecoat", "0.1.0")
  app <- load_example("dashboard")
  env <- environment(app$routes[[1]]$handler)
  # Stop the timer, because ask() waits until nothing is scheduled.
  env$update <- \() NULL
  s <- local_app(app)
  expect_match(ask(s, "/")$body, "EventSource")
  expect_gt(length(env$history), 1)
  expect_named(env$measure(env$history[[1]]), c("orders", "wait", "stock"))
})

test_that("htmx.R answers with rows", {
  skip_if_not_installed("basecoat", "0.1.0")
  s <- local_app(load_example("htmx"))
  expect_match(ask(s, "/")$body, "integrity=\"sha384-")
  rows <- ask(s, "/cars?q=MERC%20230")$body
  expect_match(rows, "^<tr>.*Merc 230")
  expect_no_match(rows, "Mazda")
  expect_match(ask(s, "/cars?q=%3Cb")$body, "No car")
  expect_match(ask(s, "/cars/1/save", "POST")$body, "Saved")
  expect_identical(ask(s, "/cars/99/save", "POST")$status, 404L)
})

test_that("whiteboard.R sends lines to the others and to latecomers", {
  skip_if_not_installed("websocket")
  s <- local_app(load_example("whiteboard"))
  expect_match(ask(s, "/")$body, "<canvas")
  join <- function() {
    got <- new.env()
    got$text <- ""
    url <- sub("^http", "ws", paste0(s$url(), "/board"))
    got$socket <- websocket::WebSocket$new(url, autoConnect = FALSE)
    got$socket$onMessage(\(event) got$text <- paste(got$text, event$data))
    got$socket$connect()
    got
  }
  has <- \(got, text) run_until(\() grepl(text, got$text, fixed = TRUE))
  ann <- join()
  expect_true(has(ann, "{\"people\":1}"))
  ben <- join()
  expect_true(has(ann, "{\"people\":2}"))
  for (text in c("not JSON", "[1,2]", "{\"a\":1}", "[1,2,3,4,5]")) {
    ann$socket$send(text)
  }
  expect_true(has(ben, "{\"lines\":[[1"))
  cyd <- join()
  expect_true(has(cyd, "{\"lines\":[[1"))
  expect_no_match(ann$text, "[[1", fixed = TRUE)
  for (got in list(ann, ben, cyd)) {
    got$socket$close()
  }
})

test_that("duckdb.R answers in three formats", {
  skip_on_cran()
  skip_if_not_installed("duckdb")
  skip_if_not_installed("nanoarrow")
  app <- suppressMessages(load_example("duckdb"))
  s <- local_app(app)
  rows <- yyjsonr::read_json_str(ask(s, "/sales?region=north&limit=3")$body)
  expect_identical(rows$region, rep("north", 3))
  csv <- ask(s, "/sales?format=csv&limit=1")$body
  expect_match(csv, "^\"id\",\"region\",\"amount\"\n0,")
  arrow <- fetch(local_url("/sales?format=arrow&limit=5", s$getPort()))
  arrow <- as.data.frame(nanoarrow::read_nanoarrow(arrow$content))
  expect_identical(arrow$id, 0:4)
  expect_match(ask(s, "/totals")$body, "\"sales\":500000")
  for (query in c("region='", "limit=0", "format=xml")) {
    path <- paste0("/sales?", encodeURI(query))
    expect_identical(ask(s, path)$status, 400L)
  }
})

test_that("project answers, and its own tests pass", {
  skip_if_not_installed("RSQLite")
  folder <- system.file("examples/project", package = "doorbell")
  s <- local_app(load_example("project/app"))
  expect_identical(
    ask(s, "/members/1/books")$body,
    "[{\"id\":1,\"title\":\"Emma\"}]"
  )
  results <- suppressMessages(
    testthat::test_dir(file.path(folder, "tests"), reporter = "silent")
  )
  results <- as.data.frame(results)
  expect_gt(sum(results$passed), 5)
  expect_identical(sum(results$failed), 0L)
})


test_that("the other examples build their apps", {
  expect_output(print(load_example("websocket")), "/rooms/{room}", fixed = TRUE)
  skip_if_not_installed("plumber2")
  expect_s3_class(load_example("plumber2"), "Fire")
})
