# Sessions and sign-in

## How sessions work

After `add_sessions()`, `req$session` is stored in an encrypted cookie in the browser.
Visitors can't read or change it, and there is no session table to keep.

- `set_session(response, user = user)` adds or replaces values, `NULL` removes one, and `clear_session()` removes all.
- Values are stored as JSON, up to 4,000 bytes.
  Store an id, a name, and a role, not a data frame.
- Call `add_sessions()` once, on the outer router.
- Set the environment variable `DOORBELL_SESSION_KEY` to a key from `create_session_key()`.
  Without it, everybody is signed out when R restarts.
  Never write the key in the code.

## End access

You can't revoke a cookie, so a change to a user applies after the next sign-in, or after `max_age` seconds.
If you must lock somebody out at once, choose one:

- a short session: `add_sessions(max_age = 3600)`
- a check in a layer on the few routes with a real risk, such as payments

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
It adds `GET /sign-in`, `GET /callback`, and `POST /sign-out`.
Install the httr2 and jose packages first.

```r
app <- router() |>
  add_sessions() |>
  add_oidc(
    issuer = "https://accounts.google.com",
    client_id = Sys.getenv("GOOGLE_CLIENT_ID"),
    client_secret = Sys.getenv("GOOGLE_CLIENT_SECRET"),
    app_url = Sys.getenv("APP_URL", "http://127.0.0.1:8080")
  )
```

- Protect routes with the `signed_in_only()` layer from `SKILL.md`.
- `req$session$user` is a list of the claims: `sub`, `name`, `email`, and `picture`.
  `sub` never changes, so use it as the id in your tables.
- Allow `{app_url}/callback` as a redirect URL at the provider.
- Don't write `/sign-in`, `/callback`, or `/sign-out` yourself.
- Sign out with a form that posts to `/sign-out`, not a link.

## Roles

Write a function that returns a layer:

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
