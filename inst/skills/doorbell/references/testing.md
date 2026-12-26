# Test an app

## Test a handler

A handler is an ordinary function.
Call it with a list of the parts of `req` that you use in it:

```r
get_user <- function(req) {
  if (req$params$id != "7") {
    abort_request(404L, list(error = "No such user"))
  }
  list(id = 7L, name = "Ann")
}

test_that("get_user() finds Ann", {
  expect_equal(get_user(list(params = list(id = "7")))$name, "Ann")
  expect_error(get_user(list(params = list(id = "8"))), "status 404")
})
```

If the handler calls `req$header("x")`, put a function in the list: `list(header = \(name) "value")`.

## Test the whole app

Start the server on a free port with `block = FALSE`.
R has to run the event loop to process a request, so a request that blocks R never ends.
These helpers send a request and run the loop:

```r
local_app <- function(app, env = parent.frame()) {
  server <- serve(app, port = 0, block = FALSE, open = FALSE)
  withr::defer(server$stop(), envir = env)
  server$url()
}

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

test_that("the app sends JSON", {
  app <- router() |> route_get("/users/{id}", get_user)
  resp <- httr2::request(local_app(app)) |>
    httr2::req_url_path("/users/7") |>
    send()
  expect_equal(httr2::resp_status(resp), 200)
  expect_equal(httr2::resp_body_string(resp), '{"id":7,"name":"Ann"}')
})
```

- Pass the database to a function that returns the app, `make_app(db)`, so that tests can use a small one in memory.
- To test a session, send the `set-cookie` value of the first response as `cookie` in the next.
- To see a redirect, don't follow it: `httr2::req_options(followlocation = FALSE)`.

## Try an app by hand

Run it in the background, ask with curl, and stop it:

```sh
Rscript app.R &
curl -i localhost:8080/health
kill %1
```

Use `curl -N` to print a stream while the server sends it.
