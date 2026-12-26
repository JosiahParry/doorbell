# Sessions and sign-in

## How sessions work

`add_sessions()` keeps `req$session` in an encrypted cookie in the browser.
Visitors can't read or change it, and there is no session table to keep.

- `set_session(response, user = user)` adds or replaces values, `NULL` removes one, and `clear_session()` removes all.
- The values travel as JSON, and the cookie holds 4,000 bytes.
  Store an id, a name, and a role, not a data frame.
- Call `add_sessions()` once, on the outer router.
- Set the environment variable `DOORBELL_SESSION_KEY` to a key from `create_session_key()`.
  Without it, every restart signs everybody out.
  Never write the key in the code.

## Look the user up once

Read the user from the database when they sign in, and store what the pages need.
Don't query the database on each request to learn who is there.

A cookie can't be revoked, so a change to a user shows after the next sign-in, or after `max_age` seconds.
If you must lock somebody out at once, choose one:

- a short session: `add_sessions(max_age = 3600)`
- a check in a layer on the few routes where it matters, such as payments

## Passwords

```r
find_user <- function(db, email, password) {
  user <- DBI::dbGetQuery(
    db,
    "SELECT * FROM users WHERE email = $1",
    list(email)
  )
  if (nrow(user) == 1 && sodium::password_verify(user$password, password)) {
    as.list(user[c("id", "name", "role")])
  }
}
```

Store `sodium::password_store(password)`, never the password.
Never leave the hash in the list that goes into the session.
`examples/sign-in.R` is the complete app.

## OpenID Connect

`add_oidc()` signs people in with Google, Okta, Keycloak, or another provider.
It adds `GET /sign-in`, `GET /callback`, and `POST /sign-out`, and needs the httr2 and jose packages.

```r
signed_in_only <- function(req) {
  if (is.null(req$session$user)) redirect("/sign-in")
}

app <- router() |>
  add_sessions() |>
  add_oidc(
    issuer = "https://accounts.google.com",
    client_id = Sys.getenv("GOOGLE_CLIENT_ID"),
    client_secret = Sys.getenv("GOOGLE_CLIENT_SECRET"),
    app_url = Sys.getenv("APP_URL", "http://127.0.0.1:8080")
  ) |>
  route_get(
    "/",
    \(req) paste("Hello,", req$session$user$name),
    layers = list(signed_in_only)
  )
```

- `req$session$user` has the claims: `sub`, `name`, `email`, and `picture`.
  `sub` never changes, so use it as the id in your tables.
- Allow `{app_url}/callback` as a redirect URL at the provider.
- Don't write `/sign-in`, `/callback`, or `/sign-out` yourself.
- Sign out with a form that posts to `/sign-out`, not a link.

## Roles

Write a function that makes the layer:

```r
allow_role <- function(role) {
  function(req) {
    if (!identical(req$session$user$role, role)) {
      response("Forbidden\n", status = 403L)
    }
  }
}

app <- router() |>
  add_sessions() |>
  route_get("/admin", "Only admins see this", layers = list(allow_role("admin")))
```

A session is for browsers.
Programs send a token in the `Authorization` header, as in `examples/api-keys.R`.
