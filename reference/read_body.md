# Decode a request body

`read_body(req)` is the same as `req$body`.

## Usage

``` r
read_body(req)
```

## Arguments

- req:

  A
  [request](https://josiahparry.github.io/doorbell/reference/request.md).

## Value

The decoded body, which
[request](https://josiahparry.github.io/doorbell/reference/request.md)
describes.

## Examples

``` r
router() |>
  route_post("/sum", \(req) list(total = sum(read_body(req)$values)))
#> <router>
#>   POST   /sum
```
