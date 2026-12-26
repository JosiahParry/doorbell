# Decode a request body

`read_body(req)` is the same as `req$body`.

## Usage

``` r
read_body(req)
```

## Arguments

|       |                            |
|-------|----------------------------|
| `req` | A [request](request.md). |

## Value

The decoded body, which [request](request.md) describes.

## Examples

``` r
router() |>
  route_post("/sum", \(req) list(total = sum(read_body(req)$values)))
```
