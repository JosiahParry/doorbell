# Remember a visitor

After `add_sessions()`, `req$session` is what you stored about the visitor: a
named list, empty for a new one.
`set_session()` adds or replaces values in it, and `clear_session()` removes
them all.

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
| `max_age` | Number. How many seconds a session lasts after the last
change to it. |
| `secure` | Bool. Send the cookie over HTTPS only? `NULL` means yes for a
request that arrived over HTTPS, which a proxy reports in
`X-Forwarded-Proto`. |
| `response` | A [`response()`](response.md) object, any value [`as_response()`](as_response.md) converts, or
a promise of one. |
| `...` | Named values. `NULL` removes one. |

## Details

The browser stores the session in an encrypted cookie. Visitors can't read or
change it, and it still works after you restart R. Read what you use about a
user once, when they sign in, and store it with `set_session()`.

You can't revoke a cookie. The values stay the same until you change them or the
session ends, so choose a `max_age` you can live with.

Values are stored as JSON, up to 4,000 bytes. Scripts in the page can't read the
cookie, and browsers don't send it with a form from another site.

## Value

`add_sessions()` returns the router. `set_session()` and
`clear_session()` return the response. `create_session_key()` returns a
string.

## The key

Set the environment variable `DOORBELL_SESSION_KEY`, for example in
`.Renviron`, and keep it secret. Create one with `create_session_key()`. If you
change the key, every session ends. Without a key, doorbell creates one each
time R starts.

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
