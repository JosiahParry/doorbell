# crud.R

List, add, edit, and delete rows of a SQLite table, with a page and a form.

```r
# List, add, edit, and delete rows of a SQLite table, with a page and a form.
#
#   Rscript -e 'source(system.file("examples/crud.R", package = "doorbell"))'
#
# Open http://127.0.0.1:8080. To keep the rows after R stops, replace
# ":memory:" with the name of a file.
#
# The packages: install.packages(c("DBI", "RSQLite")) and
# pak::pak("ricochet-rs/basecoat").

library(doorbell)
library(basecoat)
library(htmltools)

# The database ----------------------------------------------------------------

# Queries take values as parameters. Never paste them into the SQL.
db <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
DBI::dbExecute(
  db,
  "CREATE TABLE plants (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL,
    room TEXT NOT NULL,
    water_days INTEGER NOT NULL
  )"
)
DBI::dbAppendTable(
  db,
  "plants",
  data.frame(
    name = c("Monstera", "Boston fern", "Snake plant"),
    room = c("Living room", "Bathroom", "Office"),
    water_days = c(7L, 3L, 21L)
  )
)

find_plant <- function(db, id) {
  plant <- DBI::dbGetQuery(db, "SELECT * FROM plants WHERE id = $1", list(id))
  if (nrow(plant) == 0) {
    abort_request(404L)
  }
  as.list(plant)
}

# The form --------------------------------------------------------------------

read_plant <- function(req) {
  field <- function(name) {
    value <- if (is.list(req$body)) req$body[[name]]
    if (rlang::is_string(value)) trimws(value) else ""
  }
  list(
    name = field("name"),
    room = field("room"),
    water_days = suppressWarnings(as.integer(field("water_days")))
  )
}

find_mistake <- function(plant) {
  if (!nzchar(plant$name) || !nzchar(plant$room)) {
    "Enter a name and a room."
  } else if (nchar(plant$name) > 80 || nchar(plant$room) > 80) {
    "Use up to 80 characters for the name and the room."
  } else if (!plant$water_days %in% 1:90) {
    "Enter a number of days from 1 to 90."
  }
}

# The pages -------------------------------------------------------------------

page <- function(title, ..., status = 200L) {
  body <- bc_page_navbar(
    tags$div(class = "mx-auto flex max-w-2xl flex-col gap-6 p-8", ...),
    title = "Plants",
    href = "/"
  )
  response(
    bc_page(body, title = title),
    status = status,
    content_type = "text/html"
  )
}

plant_row <- function(plant) {
  tags$tr(
    tags$td(
      tags$a(
        class = "font-medium underline",
        href = paste0("/plants/", plant$id),
        plant$name
      )
    ),
    tags$td(plant$room),
    tags$td("Every ", plant$water_days, " days")
  )
}

list_plants <- function(state) {
  plants <- DBI::dbGetQuery(state$db, "SELECT * FROM plants ORDER BY name")
  rows <- lapply(seq_len(nrow(plants)), \(i) plant_row(plants[i, ]))
  page(
    "Plants",
    tags$div(
      class = "flex items-center justify-between",
      tags$h1(class = "text-3xl font-semibold", "Plants"),
      tags$a(class = "btn", href = "/new", "Add a plant")
    ),
    tags$div(
      class = "overflow-x-auto",
      tags$table(
        class = "table",
        tags$thead(
          tags$tr(tags$th("Name"), tags$th("Room"), tags$th("Water"))
        ),
        tags$tbody(rows)
      )
    )
  )
}

form_page <- function(title, action, plant = list(), mistake = NULL, ...) {
  days <- plant$water_days
  page(
    title,
    status = if (is.null(mistake)) 200L else 422L,
    bc_card(
      bc_card_header(title),
      bc_card_body(
        tags$form(
          method = "post",
          action = action,
          class = "flex flex-col gap-4",
          if (!is.null(mistake)) {
            bc_alert(title = mistake, variant = "destructive")
          },
          bc_input(
            id = "name",
            label = "Name",
            value = plant$name,
            maxlength = 80,
            required = TRUE
          ),
          bc_input(
            id = "room",
            label = "Room",
            value = plant$room,
            maxlength = 80,
            required = TRUE
          ),
          bc_input(
            id = "water_days",
            label = "Days between watering",
            type = "number",
            min = 1,
            max = 90,
            value = if (!is.null(days) && !is.na(days)) as.character(days),
            required = TRUE
          ),
          tags$div(
            class = "flex gap-2",
            bc_button("Save", type = "submit"),
            tags$a(
              class = "btn",
              `data-variant` = "outline",
              href = "/",
              "Cancel"
            )
          )
        )
      )
    ),
    ...
  )
}

new_plant <- function() form_page("Add a plant", "/plants")

edit_plant <- function(req, state) {
  plant <- find_plant(state$db, req$params$id)
  action <- paste0("/plants/", plant$id)
  delete_form <- tags$form(
    method = "post",
    action = paste0(action, "/delete"),
    bc_button("Delete this plant", type = "submit", variant = "destructive")
  )
  form_page("Edit a plant", action, plant, mistake = NULL, delete_form)
}

# The changes -----------------------------------------------------------------

# Status 303 makes the browser load the list, so a reload doesn't send the form
# again.
add_plant <- function(req, state) {
  plant <- read_plant(req)
  mistake <- find_mistake(plant)
  if (!is.null(mistake)) {
    return(form_page("Add a plant", "/plants", plant, mistake))
  }
  DBI::dbExecute(
    state$db,
    "INSERT INTO plants (name, room, water_days) VALUES ($1, $2, $3)",
    unname(plant)
  )
  redirect("/", status = 303L)
}

update_plant <- function(req, state) {
  id <- find_plant(state$db, req$params$id)$id
  plant <- read_plant(req)
  mistake <- find_mistake(plant)
  if (!is.null(mistake)) {
    action <- paste0("/plants/", id)
    return(form_page("Edit a plant", action, plant, mistake))
  }
  DBI::dbExecute(
    state$db,
    "UPDATE plants SET name = $1, room = $2, water_days = $3 WHERE id = $4",
    c(unname(plant), id)
  )
  redirect("/", status = 303L)
}

delete_plant <- function(req, state) {
  id <- find_plant(state$db, req$params$id)$id
  DBI::dbExecute(state$db, "DELETE FROM plants WHERE id = $1", list(id))
  redirect("/", status = 303L)
}

# Browsers send a header when a form is on a page of another site.
own_forms_only <- function(req) {
  if (identical(req$header("sec-fetch-site"), "cross-site")) {
    abort_request(403L)
  }
}

app <- router() |>
  add_state(db = db) |>
  route_get("/", list_plants) |>
  route_get("/new", new_plant) |>
  route_get("/plants/{id}", edit_plant) |>
  route_post("/plants", add_plant, layers = list(own_forms_only)) |>
  route_post("/plants/{id}", update_plant, layers = list(own_forms_only)) |>
  route_post(
    "/plants/{id}/delete",
    delete_plant,
    layers = list(own_forms_only)
  ) |>
  route_static("/basecoat", system.file("basecoat", package = "basecoat"))

serve(app, port = 8080)
```

