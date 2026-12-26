# Sign people in with OpenID Connect

`add_oidc()` signs people in with an identity provider, such as
Keycloak, Google, or Okta. It adds three routes:

## Usage

``` r
add_oidc(
  router,
  issuer,
  client_id,
  app_url,
  client_secret = NULL,
  scopes = c("openid", "profile", "email"),
  after_sign_in = "/",
  after_sign_out = "/"
)
```

## Arguments

- router:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- issuer:

  String. The provider's URL. doorbell reads the provider's settings
  from `{issuer}/.well-known/openid-configuration` right away.

- client_id:

  String. The id that the provider gave your app.

- app_url:

  String. The URL of your app, as visitors see it.

- client_secret:

  String. The secret that the provider gave your app, if any. Read it
  from an environment variable.

- scopes:

  Character vector. What to ask the provider for.

- after_sign_in, after_sign_out:

  String. The path to go to next.

## Value

The router.

## Details

- `GET /sign-in` sends the visitor to the provider.

- `GET /callback` is where the provider sends the visitor back.

- `POST /sign-out` ends the session here and at the provider.

`req$session$user` then has the claims about the person, such as `sub`,
`name`, `email`, and `picture`. It is `NULL` for a visitor who hasn't
signed in. `sub` is the provider's id for the person, and never changes.

`add_oidc()` uses the authorization code flow with PKCE, and checks the
provider's signature on every ID token. R handles other requests while
it waits for the provider. The function needs the `httr2` and `jose`
packages, and
[`add_sessions()`](https://josiahparry.github.io/doorbell/reference/add_sessions.md)
on the same router.

The session keeps the claims and the ID token in one cookie. Ask for
fewer `scopes` if they don't fit.

## Register the app

At the provider, allow `{app_url}/callback` as a redirect URL and
`{app_url}{after_sign_out}` as a URL to return to after signing out.

## Examples

``` r
if (FALSE) { # \dontrun{
signed_in_only <- function(req) {
  if (is.null(req$session$user)) redirect("/sign-in")
}

profile <- function(req) {
  paste("Hello,", req$session$user$name)
}

router() |>
  add_sessions() |>
  add_oidc(
    issuer = "https://accounts.google.com",
    client_id = Sys.getenv("GOOGLE_CLIENT_ID"),
    client_secret = Sys.getenv("GOOGLE_CLIENT_SECRET"),
    app_url = "http://127.0.0.1:8080"
  ) |>
  route_get("/", profile, layers = list(signed_in_only)) |>
  serve(port = 8080)
} # }
```
