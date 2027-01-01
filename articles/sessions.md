# Sessions and sign-in

Remember visitors in an encrypted cookie, with your own accounts or an identity provider.

```r
library(doorbell)

users <- list(
  "ann@example.com" = list(
    id = 7L,
    name = "Ann",
    password = sodium::password_store("tulip")
  )
)

check_password <- function(email, password) {
  user <- users[[email]]
  if (is.null(user) || !sodium::password_verify(user$password, password)) {
    return(NULL)
  }
  user[c("id", "name")]
}

sign_in <- function(req) {
  user <- check_password(req$body$email %||% "", req$body$password %||% "")
  if (is.null(user)) {
    abort_request(401L, "Wrong email or password\n")
  }
  redirect("/", status = 303L) |> set_session(user = user)
}

signed_in_only <- function(req) {
  if (is.null(req$session$user)) abort_request(401L, "Sign in first\n")
}

app <- router() |>
  add_sessions() |>
  route_post("/sign-in", sign_in) |>
  route_post("/sign-out", \() redirect("/", status = 303L) |> clear_session()) |>
  route_get(
    "/",
    \(req) paste("Hello,", req$session$user$name),
    layers = list(signed_in_only)
  )

serve(app, port = 8080)
```

```sh
curl localhost:8080/
#> Sign in first
curl -c cookies.txt localhost:8080/sign-in -d email=ann@example.com -d password=tulip
curl -b cookies.txt localhost:8080/
#> Hello, Ann
```

For pages, forms, and a database, see `sign-in.R` in the [examples](https://github.com/JosiahParry/doorbell/tree/main/inst/examples).

## Sessions

After `add_sessions()`, `req$session` is a named list, empty for a new visitor.
Add values with `set_session()`, and remove them all with `clear_session()`.

The session is stored in an encrypted cookie, so visitors can't read or change it.
The limit is 4,000 bytes.
Store an id or a few fields, not a data frame.

## Set the key

Create a key once:

```r
create_session_key()
```

Set it as the environment variable `DOORBELL_SESSION_KEY`, for example in `.Renviron`, and keep it out of Git.
Use the same key for every copy of the app.

Without a key, everybody has to sign in again after you restart R.

## When to look the user up again

You can't revoke a session.
If you delete an account or remove a role, the old values are still in the session until it expires.
On sensitive routes, look the user up in a layer:

```r
admins_only <- function(req, state) {
  user <- find_user(state$db, req$session$user$id)
  if (!identical(user$role, "admin")) abort_request(403L)
}
```

Write `find_user()` yourself.

Use `max_age` in `add_sessions()` to set how long a session lasts after its last change.

## Sign in with an identity provider

Use `add_oidc()` to sign people in with Google, Okta, Keycloak, and other OpenID Connect providers.

```r
library(doorbell)

signed_in_only <- function(req) {
  if (is.null(req$session$user)) redirect("/sign-in")
}

app <- router() |>
  add_sessions() |>
  add_oidc(
    issuer = "https://accounts.google.com",
    client_id = Sys.getenv("GOOGLE_CLIENT_ID"),
    client_secret = Sys.getenv("GOOGLE_CLIENT_SECRET"),
    app_url = "http://127.0.0.1:8080"
  ) |>
  route_get(
    "/",
    \(req) paste("Hello,", req$session$user$name),
    layers = list(signed_in_only)
  )

serve(app, port = 8080)
```

You get the routes `/sign-in`, `/callback`, and `/sign-out`.
Register `http://127.0.0.1:8080/callback` with the provider as a redirect URL.
To sign people out, use a form with `method="post"`, not a link.

`req$session$user` is a list of details from the provider, such as `name` and `email`.
Use `sub` as the id in your own tables, because it never changes.

Anybody with a Google account can sign in with Google, so check who they are before you show private data.

## Forms from other sites

The session cookie isn't sent with a form that somebody submits on another site.
It is sent when somebody follows a link, so change data only with `POST`, `PUT`, `PATCH`, or `DELETE`.
