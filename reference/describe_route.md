# Describe a route

Pass the result to `docs` in
[`route()`](https://josiahparry.github.io/doorbell/reference/route.md).
It only changes what
[`add_openapi()`](https://josiahparry.github.io/doorbell/reference/add_openapi.md)
shows. doorbell doesn't check requests or responses against it.

## Usage

``` r
describe_route(
  summary = NULL,
  description = NULL,
  query = list(),
  body = NULL,
  responses = list(),
  tags = NULL,
  ...
)
```

## Arguments

- summary:

  String. A few words. By default, the name of the handler.

- description:

  String. More text, in Markdown.

- query:

  Named list. An example value for each query parameter.

- body:

  An example of `req$body`.

- responses:

  Named list. An example for each status, such as
  `list("200" = mtcars)`. Each is what a handler can return.

- tags:

  Character vector. The groups to show the route in. By default, the
  path from
  [`nest_router()`](https://josiahparry.github.io/doorbell/reference/nest_router.md).

- ...:

  Other fields of an OpenAPI operation, such as `deprecated`.

## Value

A description, for `docs` in
[`route()`](https://josiahparry.github.io/doorbell/reference/route.md).

## Details

Write `query`, `body` and `responses` as examples. doorbell shows them,
and reads the types from them: `1L` is an integer, `1` is a number, and
a data frame is an array of objects.

## Examples

``` r
router() |>
  route_get(
    "/cars",
    \(req) head(mtcars, as.integer(req$query$n %||% "2")),
    docs = describe_route(
      "List cars",
      query = list(n = 2L),
      responses = list("200" = head(mtcars, 2))
    )
  ) |>
  add_openapi("Cars")
#> <router>
#>   GET    /cars
#>   GET    /openapi.json  # fixed response
#>   GET    /docs  # fixed response
```
