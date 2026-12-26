# Test an app

Put the app in a function, so that a test can make one without starting
a server:

``` r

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

A handler is an ordinary function. Call it with a list that has the
parts of `req` it reads:

``` r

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

These tests are fast and need no server. Most of your tests can look
like this.

## Test the whole app

To test routes, layers, and JSON, start the app on a free port and send
requests. The server and the test use the same R process, so the test
must let R answer while it waits. These two functions do that. In a
package, save them in a `testthat` helper file:

``` r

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

``` r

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

[`httr2::req_perform()`](https://httr2.r-lib.org/reference/req_perform.html)
and
[`curl::curl_fetch_memory()`](https://rdrr.io/pkg/curl/man/curl_fetch.html)
don’t work here. They block R, so the handler never runs and the test
waits forever.

## Use another database

Give `make_app()` an argument for what the tests replace, and pass it to
[`add_state()`](https://josiahparry.github.io/doorbell/reference/add_state.md):

``` r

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

For pages, start the app in another process with
[`callr::r_bg()`](https://callr.r-lib.org/reference/r_bg.html), and open
its URL with [`chromote`](https://rstudio.github.io/chromote/). A
blocking client is fine then, because the app has an R process of its
own.
