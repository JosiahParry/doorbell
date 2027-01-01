# Remember a visitor

After `add_sessions()`, `req$session` is what you stored about the visitor: a
named list, empty for a new one. Use `set_session()` to add or replace values in
it, and `clear_session()` to remove them all.

## Usage

``` r
add_sessions(
  router,
  key = Sys.getenv("DOORBELL_SESSION_KEY"),
  max_age = 7 * 24 * 60 * 60,
  secure = NULL
)

create_session_key()

set_session(response, ...)

clear_session(response)
```

## Arguments

|  |  |
|----|----|
| `router` | A [`router()`](router.md). |
| `key` | String. At least 32 characters that nobody can guess. |
| `max_age` | Number. Seconds to keep a session after the last change to it. |
| `secure` | Bool. Send the cookie over HTTPS only? Use `NULL` to do so for
requests over HTTPS. Behind a proxy, that is the value of `X-Forwarded-Proto`. |
| `response` | A [`response()`](response.md) object, any value [`as_response()`](as_response.md) converts, or
a promise of one. |
| `...` | Named values. Use `NULL` to remove one. |

## Details

The session is stored in an encrypted cookie. Visitors can't read or change it,
and it is still valid after you restart R. Read what you use about a user once,
when they sign in, and store it with `set_session()`.

You can't revoke a cookie. The values stay the same until you change them or the
session expires, so choose a `max_age` you can accept.

Values are stored as JSON, up to 4,000 bytes. You can't read the cookie in a
script on the page, and it isn't sent with a form from another site.

## Value

The router for `add_sessions()`, the response for `set_session()` and
`clear_session()`, and a string for `create_session_key()`.

## The key

Create a key with `create_session_key()`. Set it as the environment variable
`DOORBELL_SESSION_KEY`, for example in `.Renviron`, and keep it secret. If you
change the key, every session is over. Without a key, you get a new one each time
you start R.

## Examples

``` r
app <- router() |>
  add_sessions(key = create_session_key()) |>
  route_get("/", \(req) paste("Visits:", req$session$visits %||% 0)) |>
  route_get("/count", \(req) {
    redirect("/") |> set_session(visits = (req$session$visits %||% 0) + 1)
  }) |>
  route_get("/forget", \() redirect("/") |> clear_session())
```
