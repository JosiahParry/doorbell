# Add headers and cookies

`set_header()` replaces a header. `set_cookie()` adds a cookie, and
`delete_cookie()` tells the browser to forget one.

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

- response:

  A
  [`response()`](https://josiahparry.github.io/doorbell/reference/response.md)
  object, any value
  [`as_response()`](https://josiahparry.github.io/doorbell/reference/as_response.md)
  converts, or a promise of one.

- name:

  String. Name of the header or cookie.

- value:

  String. Its value. doorbell percent-encodes cookie values, and
  `req$cookies()` decodes them.

- max_age:

  Number. How many seconds the browser keeps the cookie, or `NULL` to
  keep it until someone closes the browser.

- path, domain:

  String. Where the browser sends the cookie.

- secure:

  Bool. Send the cookie over HTTPS only?

- http_only:

  Bool. Hide the cookie from scripts in the page?

- same_site:

  String. `"Lax"`, `"Strict"` or `"None"`.

## Value

The response, or a promise if `response` is a promise.

## Examples

``` r
response("hello") |>
  set_header("X-Robots-Tag", "noindex") |>
  set_cookie("theme", "dark", max_age = 86400)
#> <response 200>
#>   Content-Type: text/plain; charset=UTF-8
#>   X-Robots-Tag: noindex
#>   Set-Cookie: theme=dark; Max-Age=86400; Path=/; HttpOnly; SameSite=Lax
#> 
#> hello
```
