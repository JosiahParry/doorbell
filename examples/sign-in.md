# sign-in.R

Accounts in a database. The app reads the user once, when they sign in, and keeps them in the session.

```r
# Accounts in a database. The app reads the user once, when they sign in, and
# keeps them in the session.
#
#   Rscript -e 'source(system.file("examples/sign-in.R", package = "doorbell"))'
#
# Open http://127.0.0.1:8080 and sign in as ann@example.com, password "tulip".
#
# The packages: install.packages(c("DBI", "RSQLite", "sodium")) and
# pak::pak("ricochet-rs/basecoat").

library(doorbell)
library(basecoat)
library(htmltools)

# The database ----------------------------------------------------------------

db <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
DBI::dbWriteTable(
  db,
  "users",
  data.frame(
    id = 7L,
    email = "ann@example.com",
    name = "Ann Meadows",
    role = "admin",
    password = sodium::password_store("tulip")
  )
)
lookups <- 0

find_user <- function(db, email, password) {
  lookups <<- lookups + 1
  user <- DBI::dbGetQuery(
    db,
    "SELECT * FROM users WHERE email = $1",
    list(email)
  )
  if (nrow(user) == 1 && sodium::password_verify(user$password, password)) {
    as.list(user[c("id", "name", "email", "role")])
  }
}

# Signing in and out ----------------------------------------------------------

# The only place that reads the user from the database.
sign_in <- function(req, state) {
  form <- req$body
  if (
    !is.list(form) ||
      !rlang::is_string(form$email) ||
      !rlang::is_string(form$password)
  ) {
    abort_request(422L)
  }
  user <- find_user(state$db, form$email, form$password)
  if (is.null(user)) {
    return(redirect("/sign-in?wrong=1", status = 303L))
  }
  redirect("/", status = 303L) |> set_session(user = user)
}

sign_out <- function() {
  redirect("/sign-in", status = 303L) |> clear_session()
}

signed_in_only <- function(req) {
  if (is.null(req$session$user)) redirect("/sign-in")
}

# The pages -------------------------------------------------------------------

page <- function(title, ..., user = NULL) {
  body <- bc_page_navbar(
    tags$div(class = "mx-auto flex max-w-2xl flex-col gap-6 p-8", ...),
    title = "doorbell",
    href = "/",
    nav = if (!is.null(user)) {
      list(
        bc_nav_item("Home", href = "/", current = title == "Home"),
        bc_nav_item("Profile", href = "/profile", current = title == "Profile")
      )
    },
    end = if (!is.null(user)) {
      tags$form(
        method = "post",
        action = "/sign-out",
        bc_button("Sign out", type = "submit", variant = "outline")
      )
    }
  )
  response(bc_page(body, title = title), content_type = "text/html")
}

sign_in_page <- function(req) {
  page(
    "Sign in",
    bc_card(
      bc_card_header("Sign in"),
      bc_card_body(
        tags$form(
          method = "post",
          action = "/sign-in",
          class = "flex flex-col gap-4",
          if (!is.null(req$query$wrong)) {
            bc_alert(
              title = "Wrong email or password.",
              variant = "destructive"
            )
          },
          bc_input(
            id = "email",
            label = "Email",
            type = "email",
            required = TRUE
          ),
          bc_input(
            id = "password",
            label = "Password",
            type = "password",
            required = TRUE
          ),
          bc_button("Sign in", type = "submit")
        )
      )
    )
  )
}

home <- function(req) {
  user <- req$session$user
  page(
    "Home",
    user = user,
    tags$h1(class = "text-3xl font-semibold", "Welcome, ", user$name),
    tags$p(class = "text-muted-foreground", "Database lookups: ", lookups)
  )
}

profile <- function(req) {
  user <- req$session$user
  page(
    "Profile",
    user = user,
    bc_card(
      bc_card_header(user$name, tags$p("From the session.")),
      bc_card_body(
        tags$table(
          class = "table",
          tags$tr(tags$td("Email"), tags$td(user$email)),
          tags$tr(tags$td("Role"), tags$td(user$role))
        )
      )
    ),
    tags$p(class = "text-muted-foreground", "Database lookups: ", lookups)
  )
}

app <- router() |>
  add_sessions() |>
  add_state(db = db) |>
  route_get("/sign-in", sign_in_page) |>
  route_post("/sign-in", sign_in) |>
  route_post("/sign-out", sign_out) |>
  route_get("/", home, layers = list(signed_in_only)) |>
  route_get("/profile", profile, layers = list(signed_in_only)) |>
  route_static("/basecoat", system.file("basecoat", package = "basecoat"))

serve(app, port = 8080)
```

