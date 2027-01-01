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
s
```{r}
router() |>
  route_get("/ping", list(status = 200L)) |>
  route_get("/penguins", penguins) |>
  route_get("/", htmltools::h1("Hello, world!")) |>
  serve()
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


## Query parameters

In addition to path parameters, a route may also have query parameters.
Query parameters cannot be strongly typed. 

Query parameters are available via `req$query`

For example we can return a specified species from the `penguins` dataset

```{r}
router() |>
  route_get("/penguins", \(req) {
    subset(penguins, species == req$query$species)
  }) |>
  serve()
```

```shell
curl http://127.0.0.1:8080/penguins?species=Adelie | jq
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


```{r}
greet_person <- function(req) {
  sprintf("Hello, %s!", req$body$name)
}

router() |>
  route_post("/greet", greet_person) |>
  serve()
```

```shell
curl localhost:8080/greet -H 'content-type: application/json' -d '{"name":"Josiah"}'
```

## Async handlers

## Responses
