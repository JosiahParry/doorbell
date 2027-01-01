# Anatomy of a handler

How to create and use route handlers

Doorbell is an HTTP router where each route needs a **handler**.

Handlers define how to _handle_ the response and produce a **response**.

## Fixed responses

The simplest type of route is a "fixed response" route.
These are routes where the value of it never changes.
These are **the fastest** type of route because no computation never needs to be called and the responses are stored **in-memory** and served from Rust without ever having to call R.

To create a fixed response, the handle must be an **object**.

This router defines:

- `/ping`: a health status endpoint 
- `/penguins`: fixed JSON response
- `/`: a basic HTML landing page

```r
app <- router() |>
  route_get("/ping", list(status = 200L)) |>
  route_get("/penguins", penguins) |>
  route_get("/", htmltools::h1("Hello, world!")) |>
  serve(block = FALSE)
```

```plain
#> Serving on <http://127.0.0.1:8080>
```

```
#> <router>
#>   GET    /ping  # fixed response
#>   GET    /penguins  # fixed response
#>   GET    /  # fixed response
```




With the app running in the background and using fixed responses we can actually call this API directly.
```r
# health check
httr2::request("localhost:8080/ping") |>
  httr2::req_perform() |>
  httr2::resp_body_json()
```

```
#> $status
#> [1] 200
#> 
```

```r
# get the penguins dataset
httr2::request("localhost:8080/penguins") |>
  httr2::req_perform() |>
  httr2::resp_body_json(simplifyVector = TRUE) |>
  head()
```

```
#>   species    island bill_len bill_dep flipper_len body_mass    sex year
#> 1  Adelie Torgersen     39.1     18.7         181      3750   male 2007
#> 2  Adelie Torgersen     39.5     17.4         186      3800 female 2007
#> 3  Adelie Torgersen     40.3     18.0         195      3250 female 2007
#> 4  Adelie Torgersen       NA       NA          NA        NA   <NA> 2007
#> 5  Adelie Torgersen     36.7     19.3         193      3450 female 2007
#> 6  Adelie Torgersen     39.3     20.6         190      3650   male 2007
```

```r
# read the html
httr2::request("localhost:8080") |>
  httr2::req_perform() |>
  httr2::resp_body_html()
```

```
#> {html_document}
#> <html>
#> [1] <body><h1>Hello, world!</h1></body>
```

```r
# stop the server
app$stop()
```



All of these routes are served without ever touching R so we can get a huge performance boost by leaving R free to do computation on the routes that need it.

## Path parameters

Some routes may need to vary based on a specified route. 
For example you may have seen paths like `/user/josiah` or `/user/ricochet`.
The `/user/` is fixed but the second part is a **path parameter**.

Path parameters are acceessed via `req$params`.

Define a path parameter using `{param_name}` or `{*param_name}`.


| Path             | Value               | `req$params`   |
| ---------------- | --------------------| -------------- |
| `/files/{path}`  | `/files/a.txt`.     | `"a.txt"`.     |
| `/files/{*path}` | `/files/2026/a.txt` | `"2026/a.txt"` |

Parameters are returned as character scalars by default.
However, they can be strongly typed as well by adding `:type`.

Support types are: 

- `:int`: an integer scalar
- `:dbl`: a double scalar
- `:chr`: a character scalar

Note that `{*path}` cannot be typed.

```r
app <- router() |>
  route_get("/penguins/{island}", \(req) {
    subset(penguins, island == req$params$island)
  }) |>
  route_get("/return-path/{*path}", \(req) {
    req$params$path
  }) |>
  serve(block = FALSE)
```

```plain
#> Serving on <http://127.0.0.1:8080>
```

```
#> <router>
#>   GET    /penguins/{island}
#>   GET    /return-path/{*path}
```



:::{.callout-note}
These routes need R to create the response, so `req_perform()` would hang: R can't wait for a response and create it at the same time.
Use `req_perform_promise()` to call them from the same session.
:::

```r
# penguins from one island
httr2::request("localhost:8080/penguins/Torgersen") |>
  httr2::req_perform_promise() |>
  promises::then(\(resp) {
    httr2::resp_body_json(resp, simplifyVector = TRUE) |>
      head() |>
      print()
  })

# the rest of the path
httr2::request("localhost:8080/return-path/files/2026/a.txt") |>
  httr2::req_perform_promise() |>
  promises::then(\(resp) print(httr2::resp_body_string(resp)))
```

```
#>   species    island bill_len bill_dep flipper_len body_mass    sex year
#> 1  Adelie Torgersen     39.1     18.7         181      3750   male 2007
#> 2  Adelie Torgersen     39.5     17.4         186      3800 female 2007
#> 3  Adelie Torgersen     40.3     18.0         195      3250 female 2007
#> 4  Adelie Torgersen       NA       NA          NA        NA   <NA> 2007
#> 5  Adelie Torgersen     36.7     19.3         193      3450 female 2007
#> 6  Adelie Torgersen     39.3     20.6         190      3650   male 2007
#> [1] "files/2026/a.txt"
```

```r
# stop the server after the responses arrive
app$stop()
```



## Query parameters

In addition to path parameters, a route may also have query parameters.
Query parameters cannot be strongly typed. 

Query parameters are available via `req$query`

For example we can return a specified species from the `penguins` dataset

```r
app <- router() |>
  route_get("/penguins", \(req) {
    subset(penguins, species == req$query$species)
  }) |>
  serve(block = FALSE)
```

```plain
#> Serving on <http://127.0.0.1:8080>
```

```
#> <router>
#>   GET    /penguins
```



```shell
curl http://127.0.0.1:8080/penguins?species=Adelie | jq
```

```r
httr2::request("http://localhost:8080/penguins") |>
  httr2::req_url_query(species = "Adelie") |>
  httr2::req_perform_promise() |>
  promises::then(\(resp) {
    httr2::resp_body_json(resp, simplifyVector = TRUE) |>
      head() |>
      print()
  })
```

```
#>   species    island bill_len bill_dep flipper_len body_mass    sex year
#> 1  Adelie Torgersen     39.1     18.7         181      3750   male 2007
#> 2  Adelie Torgersen     39.5     17.4         186      3800 female 2007
#> 3  Adelie Torgersen     40.3     18.0         195      3250 female 2007
#> 4  Adelie Torgersen       NA       NA          NA        NA   <NA> 2007
#> 5  Adelie Torgersen     36.7     19.3         193      3450 female 2007
#> 6  Adelie Torgersen     39.3     20.6         190      3650   male 2007
```

```r
app$stop()
```




## Request bodies

HTTP requests with content in their bodies are accessed via `req$body` and are intelligently parsed whenever possible.

| Content Type | `req$body` |
| ------ | ---- |
| JSON | Parsed into an S3 object via yyjsonr |
| Form | returns a named list |
| Text | character scalar |
| Everything else | raw vector | 
| Empty body | `NULL` |

Note that you can register custom (de)serializers via `register_content_type()` for types not provided out of the box.


```r
greet_person <- function(req) {
  sprintf("Hello, %s!", req$body$name)
}

app <- router() |>
  route_post("/greet", greet_person) |>
  serve(block = FALSE)
```

```plain
#> Serving on <http://127.0.0.1:8080>
```

```
#> <router>
#>   POST   /greet
```



```shell
curl localhost:8080/greet -H 'content-type: application/json' -d '{"name":"Josiah"}'
```

```r
httr2::request("localhost:8080/greet") |>
  httr2::req_body_json(list(name = "Josiah")) |>
  httr2::req_perform_promise() |>
  promises::then(\(resp) print(httr2::resp_body_string(resp)))
```

```
#> [1] "Hello, Josiah!"
```

```r
app$stop()
```




## Responses
