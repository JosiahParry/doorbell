# Run other frameworks on doorbell

Call one function before the app starts, and change nothing else:

```r
mask_shiny()
shiny::runApp("my-app")
```

| App | Function |
| --- | --- |
| Shiny | `mask_shiny()` |
| plumber2 | `mask_plumber2()` |
| fiery | `mask_fiery()` |
| ambiorix | `mask_ambiorix()` |
| a package that imports from httpuv | `mask_httpuv("pkg")` |
| a package that calls `httpuv::startServer()` | `mask_httpuv("httpuv")` |

- `mask_httpuv()` returns the names of the functions it replaced.
  If it returns `NULL`, the package calls httpuv with `::`, so use `mask_httpuv("httpuv")`.
- `mask_shiny(cache_page = 60)` keeps the page in Rust for a minute.
  Leave it out if `ui` is a function that reads the request.
- `unmask_httpuv("shiny")` puts httpuv back.

## plumber2

```r
library(plumber2)
mask_plumber2()
news <- event_channel()

pa <- api() |>
  api_get("/cars", function() mtcars) |>
  api_cache("GET", "/cars", seconds = 60) |>
  api_respond("GET", "/health", "ok") |>
  api_channel("/news", news)
```

In an annotated file, `#* @cache 60` caches the route below it, and `#* @sse` gives its function a `stream`.

## Move an app to doorbell's router

| plumber | doorbell |
| --- | --- |
| `#* @get /users/<id>` | `route_get("/users/{id}", get_user)` |
| `function(id)` | `function(req)`, then `req$params$id` |
| `res$status <- 404` | `abort_request(404L, body)` |
| a filter that calls `forward()` | a layer that returns nothing |
| `#* @assets ./www /` | `route_static("/", "www")` |
