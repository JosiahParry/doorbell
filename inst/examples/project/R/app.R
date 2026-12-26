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
