# duckdb.R

Query a Parquet file with DuckDB, and send the rows as JSON, CSV, or Arrow.

```r
# Query a Parquet file with DuckDB, and send the rows as JSON, CSV, or Arrow.
#
#   Rscript -e 'source(system.file("examples/duckdb.R", package = "doorbell"))'
#
#   curl 'localhost:8080/sales?region=north&limit=2'
#   curl 'localhost:8080/sales?region=north&format=csv'
#   curl localhost:8080/totals
#
# In R, read a million rows as Arrow:
#
#   url <- "http://localhost:8080/sales?format=arrow&limit=1000000"
#   sales <- as.data.frame(nanoarrow::read_nanoarrow(url(url)))
#
# The packages: install.packages(c("DBI", "duckdb", "nanoarrow")).

library(doorbell)

db <- DBI::dbConnect(duckdb::duckdb())
regions <- c("north", "south", "east", "west")

# A file with two million rows. Use your own file, or a folder of them, such as
# "sales/*.parquet".
file <- tempfile(fileext = ".parquet")
DBI::dbExecute(
  db,
  sprintf(
    "COPY (
      SELECT
        i::INTEGER AS id,
        ['north', 'south', 'east', 'west'][i %% 4 + 1] AS region,
        (i * 7919 %% 10000) / 100.0::DOUBLE AS amount
      FROM range(2000000) AS numbers(i)
    ) TO %s (FORMAT parquet)",
    DBI::dbQuoteString(db, file)
  )
)
DBI::dbExecute(
  db,
  sprintf("CREATE VIEW sales AS FROM %s", DBI::dbQuoteString(db, file))
)

read_choice <- function(value, choices) {
  if (!rlang::is_string(value) || !value %in% choices) {
    text <- paste("Use one of", paste(choices, collapse = ", "))
    abort_request(400L, list(error = text))
  }
  value
}

find_sales <- function(req, state) {
  region <- read_choice(req$query$region %||% "all", c("all", regions))
  format <- read_choice(req$query$format %||% "json", c("json", "csv", "arrow"))
  limit <- suppressWarnings(as.integer(req$query$limit %||% "100"))
  if (length(limit) != 1 || !limit %in% 1:1e6) {
    abort_request(400L, list(error = "`limit` must be from 1 to 1000000"))
  }
  # Values go in as parameters, so nobody can change the query.
  sales <- DBI::dbGetQuery(
    state$db,
    "SELECT * FROM sales WHERE $1 IN ('all', region) ORDER BY id LIMIT $2",
    list(region, limit)
  )
  types <- c(
    json = "application/json",
    csv = "text/csv",
    arrow = "application/vnd.apache.arrow.stream"
  )
  response(sales, content_type = types[[format]])
}

count_sales <- function(state) {
  DBI::dbGetQuery(
    state$db,
    "SELECT region, count(*) AS sales, sum(amount) AS amount
    FROM sales GROUP BY region ORDER BY region"
  )
}

write_csv <- function(data) {
  utils::capture.output(utils::write.csv(data, row.names = FALSE))
}

write_arrow <- function(data) {
  connection <- rawConnection(raw(), "wb")
  on.exit(close(connection))
  nanoarrow::write_nanoarrow(data, connection)
  rawConnectionValue(connection)
}

app <- router() |>
  add_state(db = db) |>
  register_content_type("text/csv", serialize = write_csv) |>
  register_content_type(
    "application/vnd.apache.arrow.stream",
    serialize = write_arrow
  ) |>
  route_get("/sales", find_sales) |>
  route_get("/totals", count_sales, cache = 60)

serve(app, port = 8080)
```

