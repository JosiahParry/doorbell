# Read and write other formats

Use `register_content_type()` to convert bodies with a `Content-Type` to R
objects, R objects to bodies, or both. doorbell calls your functions before its
own ones for JSON, forms, text, and HTML.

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

|                |                                                           |
|----------------|-----------------------------------------------------------|
| `router`       | A [`router()`](router.md).                              |
| `content_type` | Character vector. Types such as `"application/yaml"`.     |
| `serialize`    | Function. Receives an R object, and returns text or a raw 
                  vector.                                                    |
| `deserialize`  | Function. Receives the body as a raw vector, and returns  
                  an R object.                                               |

## Details

`deserialize` returns the `req$body` of a [request](request.md). If it fails, doorbell sends
a 400 response.

`serialize` returns the body of a [`response()`](response.md) with that `content_type`.
doorbell doesn't call it for text and raw vectors, which are a body already.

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
