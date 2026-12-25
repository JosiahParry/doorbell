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

current_user <- function(session) {
  if (!is.null(session$user_id)) users[[session$user_id]]
}

members_only <- function(user) {
  if (is.null(user)) redirect("/sign-in")
}

sign_in_page <- function(query) {
  respond_html(paste0(
    "<!doctype html><title>Sign in</title>",
    if (!is.null(query$wrong)) "<p>Wrong email or password.</p>",
    "<form method=post>",
    "<input name=email type=email placeholder=Email required>",
    "<input name=password type=password placeholder=Password required>",
    "<button>Sign in</button></form>"
  ))
}

sign_in <- function(body) {
  found <- Filter(\(user) identical(user$email, body$email), users)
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

home_page <- function(user) {
  respond_html(paste0(
    "<!doctype html><title>Home</title><p>Hello, ",
    htmltools::htmlEscape(user$name),
    "</p><form method=post action=/sign-out><button>Sign out</button></form>"
  ))
}

members <- router() |>
  on_request(members_only) |>
  route_get("/", home_page)

app <- router() |>
  add_sessions() |>
  add_context(user = current_user) |>
  route_get("/sign-in", sign_in_page) |>
  route_post("/sign-in", sign_in) |>
  route_post("/sign-out", sign_out) |>
  nest_router("/", members)

serve(app, port = 8080)
