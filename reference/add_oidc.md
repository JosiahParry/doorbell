# Sign people in with OpenID Connect

Use `add_oidc()` to sign people in with an identity provider, such as Keycloak,
Google, or Okta. You get three routes:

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

|  |  |
|----|----|
| `router` | A [`router()`](router.md). |
| `issuer` | String. The provider's URL. The settings are read from
`{issuer}/.well-known/openid-configuration` right away. |
| `client_id` | String. The id of your app at the provider. |
| `app_url` | String. The URL of your app, as visitors see it. |
| `client_secret` | String. The secret of your app at the provider, if any.
Read it from an environment variable. |
| `scopes` | Character vector. What to ask the provider for. |
| `after_sign_in`, `after_sign_out` | String. The path to go to next. |

## Details

- `⁠GET /sign-in⁠`: go to the provider.

- `GET /callback`: come back from the provider.

- `POST /sign-out`: end the session here and at the provider.

`req$session$user` is then a list of claims about the person, such as `sub`,
`name`, `email`, and `picture`, or `NULL` for a visitor who hasn't signed in.
`sub` is the provider's id for the person, and never changes.

Install the `httr2` and `jose` packages, and call [`add_sessions()`](add_sessions.md) on the same
router.

The authorization code flow with PKCE is used, and the signature on every ID
token is checked. R isn't blocked during requests to the provider.

The claims and the ID token are stored in the session cookie. Ask for fewer
`scopes` if they are too large.

## Value

The router.

## Register the app

At the provider, allow `{app_url}/callback` as a redirect URL and
`⁠{app_url}{after_sign_out}⁠` as a URL to return to after signing out.

## Examples

``` r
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
```
