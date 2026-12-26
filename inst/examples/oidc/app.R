# Sign in with OpenID Connect: the authorization code flow with PKCE.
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
# The packages: install.packages(c("curl", "jose", "openssl")) and
# pak::pak("ricochet-rs/basecoat").

library(doorbell)
library(basecoat)
library(htmltools)

app_url <- Sys.getenv("APP_URL", "http://127.0.0.1:8000")
issuer <- Sys.getenv("OIDC_ISSUER", "http://127.0.0.1:8180/realms/doorbell")
client_id <- Sys.getenv("OIDC_CLIENT_ID", "doorbell-example")
callback_url <- paste0(app_url, "/callback")

# The provider ----------------------------------------------------------------

fetch_json <- function(url, form = NULL) {
  handle <- curl::new_handle()
  if (!is.null(form)) {
    curl::handle_setopt(handle, copypostfields = encode_query(form))
  }
  res <- curl::curl_fetch_memory(url, handle)
  if (res$status_code != 200) {
    stop(url, " answered ", res$status_code, ": ", rawToChar(res$content))
  }
  yyjsonr::read_json_raw(res$content, arr_of_objs_to_df = FALSE)
}

encode_query <- function(values) {
  paste0(names(values), "=", encodeURIComponent(unlist(values)), collapse = "&")
}

# The provider describes its URLs in this document.
provider <- fetch_json(paste0(issuer, "/.well-known/openid-configuration"))
stopifnot(identical(provider$issuer, issuer))

# 256 random bits, in the characters that a URL can have.
random_text <- function() {
  jose::base64url_encode(openssl::rand_bytes(32))
}

# The claims in an ID token, once its signature and contents are right.
check_id_token <- function(token, nonce) {
  key_id <- jose::jwt_split(token)$header$kid
  keys <- fetch_json(provider$jwks_uri)$keys
  key <- Filter(\(key) identical(key$kid, key_id), keys)
  if (length(key) != 1) {
    stop("The provider has no key ", key_id)
  }
  # This also refuses an expired token.
  claims <- jose::jwt_decode_sig(token, jose::read_jwk(key[[1]]))
  stopifnot(
    identical(claims$iss, issuer),
    client_id %in% claims$aud,
    is.null(claims$azp) || identical(claims$azp, client_id),
    identical(claims$nonce, nonce)
  )
  claims
}

# Signing in and out ----------------------------------------------------------

# PKCE: the provider gets the hash of `verifier` now, and `verifier` itself in
# finish_sign_in(). Someone who steals the code from the callback URL can't use
# it, because only this browser's encrypted session has `verifier`.
sign_in <- function() {
  verifier <- random_text()
  state <- random_text()
  nonce <- random_text()
  query <- encode_query(list(
    response_type = "code",
    client_id = client_id,
    redirect_uri = callback_url,
    scope = "openid profile email",
    state = state,
    nonce = nonce,
    code_challenge = jose::base64url_encode(openssl::sha256(charToRaw(
      verifier
    ))),
    code_challenge_method = "S256"
  ))
  redirect(paste0(provider$authorization_endpoint, "?", query)) |>
    clear_session() |>
    set_session(verifier = verifier, state = state, nonce = nonce)
}

finish_sign_in <- function(req) {
  started <- req$session
  # `state` proves that this browser started the sign-in.
  if (is.null(started$state) || !identical(req$query$state, started$state)) {
    abort_request(400L, "This sign-in expired. Go back and try again.\n")
  }
  # Such as when someone presses Cancel.
  if (is.null(req$query$code)) {
    return(redirect("/") |> clear_session())
  }
  tokens <- fetch_json(
    provider$token_endpoint,
    form = list(
      grant_type = "authorization_code",
      code = req$query$code,
      redirect_uri = callback_url,
      client_id = client_id,
      code_verifier = started$verifier
    )
  )
  check_id_token(tokens$id_token, started$nonce)
  redirect("/profile") |>
    clear_session() |>
    set_session(id_token = tokens$id_token)
}

# This ends the session here, and at the provider if it has a URL for that.
sign_out <- function(req) {
  if (is.null(provider$end_session_endpoint)) {
    return(redirect("/", status = 303L) |> clear_session())
  }
  query <- encode_query(list(
    client_id = client_id,
    id_token_hint = req$session$id_token,
    post_logout_redirect_uri = paste0(app_url, "/")
  ))
  redirect(paste0(provider$end_session_endpoint, "?", query), status = 303L) |>
    clear_session()
}

# Claims about the person who is signed in, or NULL. finish_sign_in() checked
# the token, and nobody can change an encrypted session.
current_user <- function(req) {
  token <- req$session$id_token
  if (!is.null(token)) jose::jwt_split(token)$payload
}

signed_in_only <- function(req) {
  if (is.null(current_user(req))) redirect("/sign-in")
}

# The pages -------------------------------------------------------------------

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
  user <- current_user(req)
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
  user <- current_user(req)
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
  user <- current_user(req)
  rows <- lapply(names(user), function(name) {
    value <- user[[name]]
    if (name %in% c("exp", "iat", "auth_time")) {
      value <- format(as.POSIXct(value), "%Y-%m-%d %H:%M:%S %Z")
    }
    tags$tr(
      tags$td(tags$code(name)),
      tags$td(class = "break-all", paste(unlist(value), collapse = ", "))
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
  route_get("/", landing) |>
  route_get("/profile", profile, layers = list(signed_in_only)) |>
  route_get("/sign-in", sign_in) |>
  route_get("/callback", finish_sign_in) |>
  route_post("/sign-out", sign_out, layers = list(signed_in_only)) |>
  route_static("/images", "images") |>
  route_static("/basecoat", system.file("basecoat", package = "basecoat"))

serve(app, port = 8000)
