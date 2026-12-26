# Allow requests from other sites

Adds cross-origin resource sharing (CORS) headers to every response, and
answers `OPTIONS` requests without calling R.

## Usage

``` r
allow_cors(
  router,
  origins = "*",
  methods = "*",
  headers = "*",
  expose = character(),
  credentials = FALSE,
  max_age = 600
)
```

## Arguments

- router:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- origins:

  Character vector. Allowed origins, such as `"https://example.com"`, or
  `"*"` for any.

- methods, headers:

  Character vector. Allowed methods and request headers, or `"*"` for
  any.

- expose:

  Character vector. Response headers that scripts may read.

- credentials:

  Bool. Allow cookies? Needs explicit `origins` and `expose`.

- max_age:

  Number. Seconds a browser may keep a preflight response.

## Value

The router, with the rules added.

## Examples

``` r
router() |>
  route_get("/cars", \() mtcars) |>
  allow_cors("https://example.com")
#> <router>
#>   GET    /cars
#>   + CORS for https://example.com
```
