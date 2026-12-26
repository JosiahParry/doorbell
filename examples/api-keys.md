# api-keys.R

API keys. The app shows a key once and stores only its hash, so nobody can read the keys from the database.

```r
# API keys. The app shows a key once and stores only its hash, so nobody can
# read the keys from the database.
#
#   Rscript -e 'source(system.file("examples/api-keys.R", package = "doorbell"))'
#
# The app prints a key for Ann when it starts. Use it here:
#
#   curl -i localhost:8080/me
#   curl -i localhost:8080/me -H 'authorization: Bearer key_...'
#
# The packages: install.packages(c("DBI", "RSQLite", "openssl")).

library(doorbell)

db <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
DBI::dbExecute(db, "CREATE TABLE keys (hash TEXT PRIMARY KEY, owner TEXT)")

# A fast hash is fine for a long random key. A password needs a slow one, such
# as sodium::password_store().
hash_key <- function(key) as.character(openssl::sha256(key))

create_key <- function(db, owner) {
  key <- paste0("key_", paste(openssl::rand_bytes(24), collapse = ""))
  DBI::dbExecute(
    db,
    "INSERT INTO keys (hash, owner) VALUES ($1, $2)",
    list(hash_key(key), owner)
  )
  key
}

find_owner <- function(req, state) {
  header <- req$header("authorization") %||% ""
  if (startsWith(header, "Bearer ")) {
    DBI::dbGetQuery(
      state$db,
      "SELECT owner FROM keys WHERE hash = $1",
      list(hash_key(sub("^Bearer ", "", header)))
    )$owner
  }
}

key_owners_only <- function(req, state) {
  if (length(find_owner(req, state)) == 0) {
    response(list(error = "Send a valid key"), status = 401L) |>
      set_header("WWW-Authenticate", "Bearer")
  }
}

# To end a key, delete its row. The next request with it gets a 401 response.
delete_keys <- function(req, state) {
  DBI::dbExecute(
    state$db,
    "DELETE FROM keys WHERE owner = $1",
    list(find_owner(req, state))
  )
  NULL
}

app <- router() |>
  add_state(db = db) |>
  route_get("/health", "ok") |>
  route_get(
    "/me",
    \(req, state) list(owner = find_owner(req, state)),
    layers = list(key_owners_only)
  ) |>
  route_get("/cars", \() head(mtcars), layers = list(key_owners_only)) |>
  route_delete("/keys", delete_keys, layers = list(key_owners_only))

message("Ann's key: ", create_key(db, "ann"))

serve(app, port = 8080)
```

