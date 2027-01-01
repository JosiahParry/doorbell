# Read and write other formats

Use `register_content_type()` to convert bodies with a `Content-Type` to R
objects, R objects to bodies, or both. Your functions have priority over the
ones for JSON, forms, text, and HTML.

## Usage

``` r
register_content_type(
  router,
  content_type,
  serialize = NULL,
  deserialize = NULL
)
```

## Arguments

|                |                                                         |
|----------------|---------------------------------------------------------|
| `router`       | A [`router()`](router.md).                            |
| `content_type` | Character vector. Types such as `"application/yaml"`.   |
| `serialize`    | Function of an R object. Return text or a raw vector.   |
| `deserialize`  | Function of the body, a raw vector. Return an R object. |

## Details

The value of `deserialize` is the `req$body` of a [request](request.md). If it fails, the
client gets a 400 response.

The value of `serialize` is the body of a [`response()`](response.md) with that
`content_type`. It isn't used for text and raw vectors, which are sent as they
are.

## Value

The router, with the type added.

## Examples

``` r
router() |>
  register_content_type(
    "text/csv",
    serialize = \(x) utils::capture.output(utils::write.csv(x)),
    deserialize = \(bytes) utils::read.csv(text = rawToChar(bytes))
  ) |>
  route_get("/cars", \() response(mtcars, content_type = "text/csv")) |>
  route_post("/rows", \(req) nrow(req$body))
```
