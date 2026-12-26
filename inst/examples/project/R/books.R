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
