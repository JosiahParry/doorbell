# Add headers and cookies

`set_header()` replaces a header. `set_cookie()` adds a cookie, and
`delete_cookie()` deletes one.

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
| `value` | String. Its value. doorbell percent-encodes cookie values, and
`req$cookies()` decodes them. |
| `max_age` | Number. How many seconds until the cookie expires, or `NULL` to
delete it when someone closes the browser. |
| `path`, `domain` | String. Where the browser sends the cookie. |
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
