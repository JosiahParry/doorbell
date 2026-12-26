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

`sign-in.R` in the [examples](https://github.com/JosiahParry/doorbell/tree/main/inst/examples) is the same app with pages, forms, and a database.

## Sessions

After `add_sessions()`, `req$session` is a named list, empty for a new visitor.
`set_session()` adds values to it, and `clear_session()` removes them all.

The browser keeps the session in an encrypted cookie.
Visitors can't read or change it, and it survives a restart of R if the key stays the same.
The cookie has room for 4,000 bytes, so store an id or a few fields, not a data frame.

## Set the key

Without a key, doorbell makes one that lasts until R stops, and a restart signs everybody out.
Create a key once:

```r
create_session_key()
```

Set it as the environment variable `DOORBELL_SESSION_KEY`, for example in `.Renviron`, and keep it out of Git.
If you run several copies of an app, give them the same key.

## When to look the user up again

The app above looks the user up once, when they sign in, and then trusts the session.
That is fast, and fine for a name or an email address.

You can't revoke a cookie, though.
If you delete an account or remove a role, the session still has the old values until it ends.
For routes where that matters, look the user up in a layer:

```r
admins_only <- function(req, state) {
  user <- find_user(state$db, req$session$user$id)
  if (!identical(user$role, "admin")) abort_request(403L)
}
```

You write `find_user()` yourself.

`max_age` in `add_sessions()` sets how long a session lasts after its last change.

## Sign in with an identity provider

`add_oidc()` signs people in with Google, Okta, Keycloak, and other OpenID Connect providers.
Your app never sees a password.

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

It adds `/sign-in`, `/callback`, and `/sign-out`.
Sign out with a form that has `method="post"`, because a link to `/sign-out` gets a 405 response.
Register `http://127.0.0.1:8080/callback` with the provider as a redirect URL.

`req$session$user` has what the provider says about the person, such as `name` and `email`.
Use `sub` as the id in your own tables, because it never changes.

The provider tells you who somebody is, and you decide what they can do.
Anybody with a Google account can sign in with Google, so check the person before you show private data.

## Forms from other sites

Browsers don't send the session cookie with a form that another site posts to your app.
A link on another site can still open a `GET` route, so change data only with `POST`, `PUT`, `PATCH`, or `DELETE`.
