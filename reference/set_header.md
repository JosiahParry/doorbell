# Add headers and cookies

Use `set_header()` to replace a header, `set_cookie()` to add a cookie, and
`delete_cookie()` to delete one.

## Usage

``` r
set_header(response, name, value)

set_cookie(
  response,
  name,
  value,
  max_age = NULL,
  path = "/",
  domain = NULL,
  secure = FALSE,
  http_only = TRUE,
  same_site = c("Lax", "Strict", "None")
)

delete_cookie(response, name, path = "/", domain = NULL, secure = FALSE)
```

## Arguments

|  |  |
|----|----|
| `response` | A [`response()`](response.md) object, any value [`as_response()`](as_response.md) converts, or
a promise of one. |
| `name` | String. Name of the header or cookie. |
| `value` | String. Its value. Cookie values are percent-encoded, and decoded in
`req$cookies()`. |
| `max_age` | Number. Seconds to keep the cookie, or `NULL` to keep it until
the browser is closed. |
| `path`, `domain` | String. Where the cookie is sent. |
| `secure` | Bool. Send the cookie over HTTPS only? |
| `http_only` | Bool. Hide the cookie from scripts in the page? |
| `same_site` | String. `"Lax"`, `"Strict"` or `"None"`. |

## Value

The response, or a promise if `response` is a promise.

## Examples

``` r
response("hello") |>
  set_header("X-Robots-Tag", "noindex") |>
  set_cookie("theme", "dark", max_age = 86400)
```
