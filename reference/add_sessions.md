# Remember a visitor

After `add_sessions()`, `req$session` is what you stored about the
visitor: a named list, empty for a new one. `set_session()` adds or
replaces values in it, and `clear_session()` removes them all.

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

- router:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- key:

  String. At least 32 characters that nobody can guess.

- max_age:

  Number. How many seconds a session lasts after the last change to it.

- secure:

  Bool. Send the cookie over HTTPS only? `NULL` means yes for a request
  that arrived over HTTPS, which a proxy reports in `X-Forwarded-Proto`.

- response:

  A
  [`response()`](https://josiahparry.github.io/doorbell/reference/response.md)
  object, any value
  [`as_response()`](https://josiahparry.github.io/doorbell/reference/as_response.md)
  converts, or a promise of one.

- ...:

  Named values. `NULL` removes one.

## Value

`add_sessions()` returns the router. `set_session()` and
`clear_session()` return the response. `create_session_key()` returns a
string.

## Details

The browser keeps the session in an encrypted cookie, so visitors can't
read or change it, and it survives a restart of R. Read what you need
about a user once, when they sign in, and store it with `set_session()`.

A cookie can't be revoked. What you stored stays the same until you
change it or the session ends, so choose a `max_age` you can live with.

The cookie holds 4,000 bytes, and stores values as JSON. Scripts in the
page can't read it, and other sites can't post a form with it.

## The key

Set the environment variable `DOORBELL_SESSION_KEY`, for example in
`.Renviron`, and keep it secret. `create_session_key()` makes one. A new
key ends every session. Without a key, doorbell makes one that lasts
until R stops.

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
