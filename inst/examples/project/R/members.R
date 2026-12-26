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
