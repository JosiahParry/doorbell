# Accounts with a password, and pages only members can open.
#
#   Rscript -e 'source(system.file("examples/sign-in.R", package = "doorbell"))'
#
# Open http://127.0.0.1:8080 and sign in as ann@example.com, password "tulip".

library(doorbell)

# A real app reads these from a database.
users <- list(
  `1` = list(
    id = "1",
    name = "Ann",
    email = "ann@example.com",
    password = sodium::password_store("tulip")
  )
)

find_user <- function(req, state) {
  id <- req$session$user_id
  if (!is.null(id)) state$users[[id]]
}

members_only <- function(req, state) {
  if (is.null(find_user(req, state))) redirect("/sign-in")
}

html <- function(...) response(paste0(...), content_type = "text/html")

sign_in_page <- function(req) {
  html(
    "<!doctype html><title>Sign in</title>",
    if (!is.null(req$query$wrong)) "<p>Wrong email or password.</p>",
    "<form method=post>",
    "<input name=email type=email placeholder=Email required>",
    "<input name=password type=password placeholder=Password required>",
    "<button>Sign in</button></form>"
  )
}

sign_in <- function(req, state) {
  body <- req$body
  found <- Filter(\(user) identical(user$email, body$email), state$users)
  ok <- length(found) == 1 &&
    rlang::is_string(body$password) &&
    sodium::password_verify(found[[1]]$password, body$password)
  if (!ok) {
    return(redirect("/sign-in?wrong=1"))
  }
  redirect("/") |> set_session(user_id = found[[1]]$id)
}

sign_out <- function() {
  redirect("/sign-in") |> clear_session()
}

home_page <- function(req, state) {
  user <- find_user(req, state)
  html(
    "<!doctype html><title>Home</title><p>Hello, ",
    htmltools::htmlEscape(user$name),
    "</p><form method=post action=/sign-out><button>Sign out</button></form>"
  )
}

app <- router() |>
  add_sessions() |>
  add_state(users = users) |>
  route_get("/sign-in", sign_in_page) |>
  route_post("/sign-in", sign_in) |>
  route_post("/sign-out", sign_out) |>
  route_get("/", home_page, layers = list(members_only))

serve(app, port = 8080)
