# Test an app

Test handlers as functions, then test the whole app with real requests.

Put the app in a function, so that a test can make one without starting a server:

```r
library(doorbell)

find_user <- function(req) {
  if (req$params$id != "7") {
    abort_request(404L, list(error = "No such user"))
  }
  list(id = 7L, name = "Ann")
}

make_app <- function() {
  router() |>
    route_get("/users/{id}", find_user)
}
```

The last line of `app.R` is then `serve(make_app(), port = 8080)`.

## Test a handler

A handler is an ordinary function.
Call it with a list of the parts of `req` that you use in it:

```r
library(testthat)

test_that("find_user() finds Ann", {
  req <- list(params = list(id = "7"))
  expect_equal(find_user(req)$name, "Ann")
})

test_that("find_user() refuses an unknown id", {
  req <- list(params = list(id = "8"))
  expect_error(find_user(req))
})
```

These tests are fast because you don't start a server, and most of your tests can look like this.

## Test the whole app

To test routes, layers, and JSON, start the app on a free port and send requests.
The server and the test run in the same R process, so you have to let R process requests during the test.
Use these two functions for that.
In a package, save them in a `testthat` helper file:

```r
# Serve `app` until the test ends, and return its URL.
local_app <- function(app, env = parent.frame()) {
  server <- serve(app, port = 0, block = FALSE, open = FALSE)
  withr::defer(server$stop(), envir = env)
  server$url()
}

# Send a request with httr2 while the app answers.
send <- function(req) {
  result <- NULL
  req |>
    httr2::req_error(is_error = \(resp) FALSE) |>
    httr2::req_perform_promise() |>
    promises::then(\(resp) result <<- resp, \(error) result <<- error)
  while (is.null(result)) {
    later::run_now(1)
  }
  result
}
```

Then write tests:

```r
test_that("GET /users/7 sends Ann as JSON", {
  url <- local_app(make_app())
  resp <- httr2::request(url) |>
    httr2::req_url_path("/users/7") |>
    send()
  expect_equal(httr2::resp_status(resp), 200)
  expect_equal(httr2::resp_body_string(resp), '{"id":7,"name":"Ann"}')
})

test_that("GET /users/8 is a 404", {
  url <- local_app(make_app())
  resp <- httr2::request(url) |>
    httr2::req_url_path("/users/8") |>
    send()
  expect_equal(httr2::resp_status(resp), 404)
})
```

You can't use `httr2::req_perform()` or `curl::curl_fetch_memory()` here, because they block R.
The handler never runs, and the test never ends.

## Use another database

Add an argument to `make_app()` for what you replace in tests, and pass it to `add_state()`:

```r
make_app <- function(db) {
  router() |>
    add_state(db = db) |>
    route_get("/tables", \(state) list(tables = DBI::dbListTables(state$db)))
}

test_that("a new database has no tables", {
  db <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  withr::defer(DBI::dbDisconnect(db))
  resp <- httr2::request(local_app(make_app(db))) |>
    httr2::req_url_path("/tables") |>
    send()
  expect_equal(httr2::resp_body_string(resp), '{"tables":[]}')
})
```

## Test in the browser

For pages, start the app in another process with `callr::r_bg()`, and open its URL with [`chromote`](https://rstudio.github.io/chromote/).
There you can use a client that blocks R, because the app runs in another R process.
