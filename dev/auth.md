# Hooks, provided values and sessions

## What people want to say

| In words | In code |
| --- | --- |
| Give my handlers the signed-in user. | `provide(user = current_user)` |
| Before this section answers, check something. | `on_request(\(user) if (is.null(user)) redirect("/sign-in"))` |
| Before a response leaves, change or log it. | `on_response(\(response) set_header(response, "X-A", "1"))` |
| Put these routes under `/admin`. | `nest_router("/admin", admin)` |
| Remember this browser. | `redirect("/") \|> set_session(user_id = 7)` |
| Forget it. | `redirect("/") \|> clear_session()` |

There is one rule to learn, and handlers already follow it: a function receives the arguments it names.

## A complete app

```r
current_user <- function(session) find_user(session$user_id)

members_only <- function(user) {
  if (is.null(user)) redirect("/sign-in")
}

sign_in <- function(body) {
  user <- check_password(body$email, body$password)
  if (is.null(user)) {
    return(redirect("/sign-in?wrong=1"))
  }
  redirect("/account") |> set_session(user_id = user$id)
}

sign_out <- function() {
  redirect("/sign-in") |> clear_session()
}

account <- router() |>
  on_request(members_only) |>
  route_get("/", \(user) paste("Hello", user$name)) |>
  chime::route_app("/settings", settings)

router() |>
  add_sessions() |>
  provide(user = current_user, db = pool) |>
  route_app("/sign-in", sign_in_page) |>
  route_post("/sign-in", sign_in) |>
  route_post("/sign-out", sign_out) |>
  nest_router("/account", account) |>
  serve()
```

## `provide()`

`provide(router, ...)` names values that every function in the router and in nested routers can ask for.

- A function runs once per request, when something first asks for the value. It receives the arguments it names, so one value can build on another.
- Anything else is the value. Wrap a function in `\()` to provide the function itself.
- A provided promise is resolved before the function that asked for it runs. Otherwise `is.null(user)` would be `FALSE` for a user who has not loaded, and the check would let everyone in.
- A nested router's value wins over the outer router's.
- `serve()` stops with an error if a function names something that nothing provides, or if values need each other in a circle.
- The argument `provided` is a function that looks a value up by name. chime uses it for `use_context()`.

Nothing runs for a request that never asks, so an app can provide a user everywhere and still serve files and cached pages without calling R.

A cached route may not use a value that a function provides: the first visitor's answer would go to everyone.

## `on_request()` and `on_response()`

These replace `add_middleware(\(req, forward) ...)`.
`forward()` meant "run the rest and give me its response", which nobody could guess.
Two hooks cover what it did, and each one says when it runs.

| Hook returns | `on_request()` | `on_response()` |
| --- | --- | --- |
| `NULL` | continue | keep the response |
| a response | send it, and skip the handler | send it instead |
| a promise | wait for one of the two | wait for one of the two |
| anything else | error 500 | error 500 |

The last row matters.
A check that ends in `list(error = "no")` has to stop the request, so doorbell never guesses that a strange value means "continue".

- Request hooks run from the outer router to the inner one, response hooks from the inner to the outer.
- Response hooks run for every response of the router's handlers: refusals and errors too.
- Request hooks also run before a WebSocket or an event channel opens. A refused client gets the hook's response and never connects.
- `serve()` refuses static files and cached routes in a router with request hooks, because Rust answers those without R.
- `on_error()` is the new name of `route_error()`. Its function names `error`, `req` or anything provided.

Lost: code that has to surround the handler, such as `withr::with_options()`. A handler can call that itself.

## `nest_router()`

The new name of `mount()`, with the same arguments and behavior.

## Sessions

`add_sessions(router, key, max_age, secure)` gives handlers a `session` argument, a named list that is empty for a new visitor.
`set_session(response, ...)` adds or replaces values, and `NULL` removes one.
`clear_session(response)` removes them all.

- The browser stores the session in one encrypted cookie. No database, and it survives a restart.
- Rust encrypts it with AES-256-GCM from the `cookie` crate. openssl's `aes_gcm_encrypt()` returns no authentication tag, so a changed cookie would still decrypt.
- The expiry is inside the encrypted value, because a client can ignore `Max-Age`.
- `key` defaults to the environment variable `DOORBELL_SESSION_KEY`. Without one, doorbell makes a temporary key and says that sessions end when R stops.
- The cookie is `HttpOnly` and `SameSite=Lax`, so scripts can't read it and other sites can't post with it. It is `Secure` when the request came over HTTPS, which a proxy reports in `X-Forwarded-Proto`.
- A session over 4,000 bytes is an error, because browsers drop larger cookies silently.
- `set_session()` without `add_sessions()` is an error.
- A cookie can't be revoked. Store an id and look the user up on every request, as `current_user()` does, and removing the user ends the session.

## chime

- The app function names provided values, as handlers do: `\(user) ...`.
- `use_context("user")` finds any provided value in any component.
- `route_app()` works in a router with request hooks. The socket passes the same check as the page, again on every reconnect.
- `reload_pages(\(user) identical(user$id, id))` reloads the open tabs it returns `TRUE` for, and drops their state at once. A page reads its user when it loads, so signing out in one tab must reach the others.
- Sign-in is an ordinary form with `method = "post"`. A WebSocket message can't set a cookie.

## Left out

- Passwords. `sodium::password_store()` and `sodium::password_verify()` do this well.
- "Sign in with ...". It needs two routes and `set_session()`, so it can be a package on top.
- Files behind a check. `route_static()` stays public for now.

## Build order

1. `provide()`, `on_request()`, `on_response()`, `on_error()`, `nest_router()`.
2. Checks in front of WebSockets and event channels.
3. Sessions.
4. chime.
