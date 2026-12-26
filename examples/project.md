# project

An app in several files, with tests and a file for deployment.

## app.R

```r
# An app in several files, with tests and a file for deployment.
#
#   app.R          connects to the database and starts the app
#   R/app.R        puts the routers together
#   R/books.R      the routes under /books
#   R/members.R    the routes under /members
#   tests/         tests that send requests to the app
#   _server.yml    tells a hosting platform how to start the app
#
# Copy the folder and go to it:
#
#   cp -r "$(Rscript -e 'cat(system.file("examples/project", package = "doorbell"))')" library
#   cd library
#
# Then run the app, or its tests:
#
#   Rscript app.R
#   Rscript -e 'testthat::test_dir("tests")'
#
#   curl localhost:8080/books
#   curl localhost:8080/members/1/books
#   curl -X POST localhost:8080/books/2/lend -H 'content-type: application/json' \
#     -d '{"member": 1}'
#
# The packages: install.packages(c("DBI", "RSQLite", "curl", "testthat", "withr")).

library(doorbell)

for (file in list.files("R", full.names = TRUE)) {
  source(file, local = TRUE)
}

db <- connect_db(Sys.getenv("LIBRARY_DB", ":memory:"))
app <- create_app(db)

serve(app, port = 8080)
```

## _server.yml

```yml
engine: doorbell
constructor: app.R
options:
  host: 0.0.0.0
  port: 8000
```

## R/app.R

```r
# Creates the tables in a new database.
connect_db <- function(path) {
  db <- DBI::dbConnect(RSQLite::SQLite(), path)
  if (!DBI::dbExistsTable(db, "members")) {
    members <- data.frame(id = 1:2, name = c("Ann", "Ben"))
    books <- data.frame(
      id = 1:3,
      title = c("Emma", "Dracula", "Middlemarch"),
      lent_to = c(1L, NA, NA)
    )
    DBI::dbWriteTable(db, "members", members)
    DBI::dbWriteTable(db, "books", books)
  }
  db
}

# The tests call this with a database of their own.
create_app <- function(db) {
  router() |>
    add_state(db = db) |>
    route_get("/health", "ok") |>
    nest_router("/books", books_router()) |>
    nest_router("/members", members_router())
}
```

## R/books.R

```r
books_router <- function() {
  router() |>
    route_get("/", list_books) |>
    route_get("/{id}", \(req, state) find_book(state$db, req$params$id)) |>
    route_post("/{id}/lend", lend_book) |>
    route_post("/{id}/return", return_book)
}

list_books <- function(state) {
  DBI::dbGetQuery(state$db, "SELECT * FROM books ORDER BY title")
}

find_book <- function(db, id) {
  book <- DBI::dbGetQuery(db, "SELECT * FROM books WHERE id = $1", list(id))
  if (nrow(book) == 0) {
    abort_request(404L, list(error = "No such book"))
  }
  as.list(book)
}

lend_book <- function(req, state) {
  book <- find_book(state$db, req$params$id)
  member <- if (is.list(req$body)) req$body$member
  if (!rlang::is_scalar_integerish(member)) {
    abort_request(422L, list(error = "`member` must be a number"))
  }
  member <- find_member(state$db, member)
  if (!is.na(book$lent_to)) {
    abort_request(409L, list(error = "Somebody has this book"))
  }
  DBI::dbExecute(
    state$db,
    "UPDATE books SET lent_to = $1 WHERE id = $2",
    list(member$id, book$id)
  )
  find_book(state$db, book$id)
}

return_book <- function(req, state) {
  book <- find_book(state$db, req$params$id)
  DBI::dbExecute(
    state$db,
    "UPDATE books SET lent_to = NULL WHERE id = $1",
    list(book$id)
  )
  find_book(state$db, book$id)
}
```

## R/members.R

```r
members_router <- function() {
  router() |>
    route_get("/", \(state) DBI::dbReadTable(state$db, "members")) |>
    route_get("/{id}", \(req, state) find_member(state$db, req$params$id)) |>
    route_get("/{id}/books", list_loans)
}

find_member <- function(db, id) {
  member <- DBI::dbGetQuery(
    db,
    "SELECT * FROM members WHERE id = $1",
    list(id)
  )
  if (nrow(member) == 0) {
    abort_request(404L, list(error = "No such member"))
  }
  as.list(member)
}

list_loans <- function(req, state) {
  member <- find_member(state$db, req$params$id)
  DBI::dbGetQuery(
    state$db,
    "SELECT id, title FROM books WHERE lent_to = $1",
    list(member$id)
  )
}
```

## tests/helper.R

```r
library(doorbell)

for (file in list.files("../R", full.names = TRUE)) {
  source(file)
}

# Start the app with a new database, and stop it when the test ends.
local_library <- function(env = parent.frame()) {
  db <- connect_db(":memory:")
  server <- serve(create_app(db), port = 0, block = FALSE, open = FALSE)
  withr::defer(
    {
      server$stop()
      DBI::dbDisconnect(db)
    },
    envir = env
  )
  server
}

# The app runs in this process, so R has to answer the request while it waits.
# curl_fetch_multi() returns at once, and run_now() runs the handlers.
ask <- function(server, path, method = "GET", body = NULL) {
  handle <- curl::new_handle(customrequest = method)
  if (!is.null(body)) {
    json <- yyjsonr::write_json_str(body, auto_unbox = TRUE)
    curl::handle_setopt(handle, copypostfields = json)
    curl::handle_setheaders(handle, "content-type" = "application/json")
  }
  result <- NULL
  curl::curl_fetch_multi(
    paste0(server$url(), path),
    done = \(response) result <<- response,
    fail = \(message) stop(message),
    handle = handle
  )
  while (is.null(result)) {
    curl::multi_run(timeout = 0)
    later::run_now(0.01)
  }
  list(
    status = result$status_code,
    body = yyjsonr::read_json_raw(result$content)
  )
}
```

## tests/test-books.R

```r
test_that("a member borrows and returns a book", {
  server <- local_library()

  lent <- ask(server, "/books/2/lend", "POST", list(member = 2))
  expect_equal(lent$status, 200)
  expect_equal(lent$body$lent_to, 2)
  expect_equal(ask(server, "/members/2/books")$body$title, "Dracula")

  again <- ask(server, "/books/2/lend", "POST", list(member = 1))
  expect_equal(again$status, 409)

  expect_equal(ask(server, "/books/2/return", "POST")$status, 200)
  expect_length(ask(server, "/members/2/books")$body, 0)
})

test_that("mistakes get an answer that explains them", {
  server <- local_library()
  expect_equal(ask(server, "/books/9")$body$error, "No such book")
  expect_equal(ask(server, "/books/2/lend", "POST")$status, 422)
  expect_equal(
    ask(server, "/books/2/lend", "POST", list(member = 9))$status,
    404
  )
})
```

