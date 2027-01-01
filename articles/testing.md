# Test an app

Test handlers as functions, then test the whole app with real requests.

Create the app in a function, so that you can test it without `serve()`:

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

End `app.R` with `serve(make_app(), port = 8080)`.

## Test a handler

Call the handler with a list of the parts of `req` that you use in it:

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

Write most of your tests like this, because you don't have to start a server.

## Test the whole app

To test routes, layers, and JSON, start the app on a free port and send requests.
R has to be free to handle them during the test, so use these two functions.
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

Don't use `httr2::req_perform()` or `curl::curl_fetch_memory()` here.
They block R, so the handler is never called and the test never ends.

## Use another database

Add an argument to `make_app()` for the database, and pass it to `add_state()`:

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

Start the app in another process with `callr::r_bg()`, and open its URL with [`chromote`](https://rstudio.github.io/chromote/).
You can use a client that blocks R here.
