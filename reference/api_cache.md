# Answer 'plumber2' routes from 'Rust'

With these, 'Rust' can send a response without running 'plumber2'. Call
[`mask_plumber2()`](mask_fiery.md) first, and add them before you start the API.

## Usage

``` r
api_cache(api, method, path, seconds)

api_respond(api, method, path, response)

api_channel(api, path, channel)
```

## Arguments

|            |                                                               |
|------------|---------------------------------------------------------------|
| `api`      | A 'plumber2' API.                                             |
| `method`   | String. An HTTP method.                                       |
| `path`     | String. A path in 'plumber2' syntax, such as `"/users/<id>"`. |
| `seconds`  | Number. How long to keep a response.                          |
| `response` | Any value [`as_response()`](as_response.md) converts.       |
| `channel`  | An [`event_channel()`](event_channel.md).                   |

## Details

- `api_cache()` caches successful `GET` responses in memory, with the rules
  in [`route()`](route.md). In an annotated file, `⁠#* @cache 60⁠` does the same for the
  route below it.

- `api_respond()` always sends the same response.

- `api_channel()` subscribes clients to an [`event_channel()`](event_channel.md).

## Value

The API.

## Examples

``` r
library(plumber2)
news <- event_channel()

api() |>
  api_get("/cars", function() mtcars) |>
  api_cache("GET", "/cars", seconds = 60) |>
  api_respond("GET", "/health", "ok") |>
  api_channel("/news", news)
```
