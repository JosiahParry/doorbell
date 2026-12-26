# oidc

Sign in with OpenID Connect. add_oidc() does the work.

## app.R

```r
# Sign in with OpenID Connect. add_oidc() does the work.
#
# In a copy of this folder, start Keycloak, which is an identity provider:
#
#   docker run --rm --name doorbell-keycloak --publish 127.0.0.1:8180:8180 \
#     --volume "$PWD/realm.json:/opt/keycloak/data/import/realm.json:ro" \
#     quay.io/keycloak/keycloak:26.4 start-dev --import-realm --http-port=8180
#
# When it says "Listening on", run this app with `Rscript app.R`.
# Open http://127.0.0.1:8000 and sign in as ann, password "tulip".
#
# For another provider, set OIDC_ISSUER and OIDC_CLIENT_ID, and register
# http://127.0.0.1:8000/callback there as a redirect URL.
#
# The packages: install.packages(c("httr2", "jose")) and
# pak::pak("ricochet-rs/basecoat").

library(doorbell)
library(basecoat)
library(htmltools)

signed_in_only <- function(req) {
  if (is.null(req$session$user)) redirect("/sign-in")
}

user_avatar <- function(user, size = "default") {
  name <- user$name %||% user$sub
  bc_avatar(
    src = user$picture,
    alt = name,
    fallback = if (is.null(user$picture)) toupper(substr(name, 1, 1)),
    size = size
  )
}

page <- function(req, title, ...) {
  user <- req$session$user
  path <- req$path()
  account <- if (is.null(user)) {
    tags$a(class = "btn", href = "/sign-in", "Sign in")
  } else {
    tagList(
      tags$a(
        href = "/profile",
        `aria-label` = "Your profile",
        user_avatar(user)
      ),
      tags$form(
        method = "post",
        action = "/sign-out",
        bc_button("Sign out", type = "submit", variant = "outline")
      )
    )
  }
  body <- bc_page_navbar(
    tags$div(class = "mx-auto flex max-w-2xl flex-col gap-6 p-8", ...),
    title = "doorbell",
    href = "/",
    nav = list(
      bc_nav_item("Home", href = "/", current = path == "/"),
      bc_nav_item("Profile", href = "/profile", current = path == "/profile")
    ),
    end = account
  )
  response(bc_page(body, title = title), content_type = "text/html")
}

landing <- function(req) {
  user <- req$session$user
  page(
    req,
    "Home",
    tags$h1(
      class = "text-3xl font-semibold",
      if (is.null(user)) "Welcome" else paste("Welcome,", user$name)
    ),
    tags$p(
      class = "text-muted-foreground",
      "This app signs people in with OpenID Connect and PKCE."
    ),
    tags$div(
      if (is.null(user)) {
        tags$a(class = "btn", href = "/sign-in", "Sign in")
      } else {
        tags$a(class = "btn", href = "/profile", "View your profile")
      }
    )
  )
}

profile <- function(req) {
  user <- req$session$user
  rows <- lapply(names(user), function(name) {
    value <- user[[name]]
    if (name %in% c("exp", "iat", "auth_time")) {
      value <- format(as.POSIXct(value), "%Y-%m-%d %H:%M:%S %Z")
    }
    tags$tr(
      tags$td(tags$code(name)),
      tags$td(
        style = "white-space: normal; word-break: break-all",
        paste(unlist(value), collapse = ", ")
      )
    )
  })
  page(
    req,
    "Profile",
    tags$div(
      class = "flex items-center gap-4",
      user_avatar(user, size = "lg"),
      tags$div(
        tags$h1(class = "text-2xl font-semibold", user$name),
        tags$p(class = "text-muted-foreground", user$email)
      )
    ),
    bc_card(
      bc_card_header("Claims", tags$p("What the provider says about you.")),
      bc_card_body(
        tags$table(
          class = "table",
          tags$thead(tags$tr(tags$th("Claim"), tags$th("Value"))),
          tags$tbody(rows)
        )
      )
    )
  )
}

app <- router() |>
  add_sessions() |>
  add_oidc(
    issuer = Sys.getenv("OIDC_ISSUER", "http://127.0.0.1:8180/realms/doorbell"),
    client_id = Sys.getenv("OIDC_CLIENT_ID", "doorbell-example"),
    app_url = "http://127.0.0.1:8000",
    after_sign_in = "/profile"
  ) |>
  route_get("/", landing) |>
  route_get("/profile", profile, layers = list(signed_in_only)) |>
  route_static("/images", "images") |>
  route_static("/basecoat", system.file("basecoat", package = "basecoat"))

serve(app, port = 8000)
```

