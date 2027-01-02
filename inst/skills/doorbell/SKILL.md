---
name: doorbell
description: >
  Build and test web apps and HTTP APIs in R with the doorbell package. Use when
  code calls library(doorbell), router(), route_get(), serve(), event_channel()
  or mask_shiny(), or when someone wants a fast R API, a web page from R, sign-in
  and sessions, OpenAPI documentation, server-sent events, WebSockets, a chat
  with a language model, an MCP server, or to run Shiny, plumber2, fiery or
  ambiorix on a faster server.
---

# doorbell

doorbell is an HTTP and WebSocket server for R.
Rust threads match routes, serve files, cache responses, and deliver events.
R runs only handlers, one at a time.

## Start with this

```r
library(doorbell)

get_user <- function(req) {
  if (req$params$id != "7") {
    abort_request(404L, list(error = "No such user"))
  }
  list(id = 7L, name = "Ann")
}

add_user <- function(req) {
  if (!is.list(req$body) || !is.character(req$body$name)) {
    abort_request(422L, list(error = "`name` must be a string"))
  }
  response(req$body, status = 201L)
}

app <- router() |>
  route_get("/health", "ok") |>
  route_get("/users/{id}", get_user) |>
  route_post("/users", add_user)

serve(app, port = 8080)
```

`route_get()`, `route_post()`, `route_put()`, `route_patch()`, and `route_delete()` add a route.
`route()` accepts any method, `route_static("/assets", "www")` serves a folder, and `route_fallback()` is for requests that match no route.
`nest_router("/users", users)` puts another router under a path.

## Handlers

Write a handler with the arguments `req`, `state`, both, or neither.
`serve()` stops with an error for any other argument without a default, so path parameters are in `req$params$id`, never an argument `id`.

| Read | Contents |
| --- | --- |
| `req$params` | the `{name}` parts of the path, as strings. `{id:int}` is an integer and `{x:dbl}` a number, and other text gets a 404 |
| `req$query` | the query string, as strings. A vector if the key is repeated |
| `req$body` | decoded JSON or form, a string for text, otherwise raw. `NULL` if empty |
| `req$session` | what `set_session()` stored |
| `req$header("x")`, `req$cookies()`, `req$method()`, `req$path()` | functions, so call them |
| `stream$next_chunk()` | a large body in chunks, in a handler that you wrap in `stream_request()` |
| `state$db` | what `add_state(db = )` stored |

| Return | Response |
| --- | --- |
| string | text |
| list, data frame, number | JSON, where a vector of length one is a single value. Use `I()` for an array |
| htmltools tags | HTML |
| `NULL` | empty 204 |
| promise | its value, when it's ready. R isn't blocked until then |
| `response()`, `response_file()`, `redirect()` | as built |
| `stream_response()`, `stream_events()` | a stream |

- Send an HTML string with `response(html, content_type = "text/html")`.
  To send every value of a handler in one format, use `route_get("/page", make_page, content_type = "text/html")`.
- doorbell adds no doctype. For a whole page from htmltools, return `tagList(HTML("<!doctype html>"), tags$html(...))`.
- Anybody can send any path, query, and body. Convert and check them.
- `abort_request(status, body)` stops a handler, even from a function that the handler calls.
- For any other error, doorbell sends a plain 500, and prints the message in the R console only.
  `set_error_handler()` changes that.

## Layers and state

`layers` are functions that run in order before the handler.
Return `NULL` from a layer to continue.
Return a `response()` or `redirect()`, or call `abort_request()`, to send that and skip the rest.
Any other value is an error.
To store a value for the handler, write `req$user <- user`, and end the layer with `NULL`.

```r
check_token <- function(req, state) {
  if (!identical(req$header("authorization"), paste("Bearer", state$token))) {
    response(list(error = "Unauthorized"), status = 401L)
  }
}

app <- router() |>
  add_state(token = "secret") |>
  route_get("/report", \() mtcars, layers = list(check_token))
```

To check every route of a router, use `nest_router("/admin", admin, layers = list(check_token))`.
These layers run before the route's own.

Use `state` for what every request shares, such as a database connection.
Use the session for values of one visitor.

## Sessions and sign-in

Look the user up once, when they sign in.
Store what you use on the pages, and read it from `req$session`:

```r
sign_in <- function(req, state) {
  form <- req$body
  if (
    !is.list(form) ||
      !rlang::is_string(form$email) ||
      !rlang::is_string(form$password)
  ) {
    abort_request(422L)
  }
  user <- find_user(state$db, form$email, form$password)
  if (is.null(user)) {
    return(redirect("/sign-in?wrong=1", status = 303L))
  }
  redirect("/", status = 303L) |> set_session(user = user)
}

signed_in_only <- function(req) {
  if (is.null(req$session$user)) redirect("/sign-in")
}

app <- router() |>
  add_sessions() |>
  add_state(db = db) |>
  route_post("/sign-in", sign_in) |>
  route_post("/sign-out", \() redirect("/sign-in") |> clear_session()) |>
  route_get(
    "/",
    \(req) paste("Hello,", req$session$user$name),
    layers = list(signed_in_only)
  )
```

You write `find_user()`, which returns a small list such as `list(id = 7, name = "Ann")`.
Browsers don't send the session cookie when another site posts a form, so you don't have to add a token to forms.
This applies to `POST` routes only, so never change data in a `GET` route.

For Google, Okta, Keycloak, and other providers, use `add_oidc()`.
Read `references/sessions.md` before you write either.

## Keep R free

One slow handler delays everyone.

- Give a value, not a function, for a constant response: `route_get("/health", "ok")`.
- Cache what is the same for everybody: `route_get("/report", make_report, cache = 60)`.
  You can't use both `cache` and `layers` on a route. Never read cookies in a cached handler.
- Return a promise for slow work, such as `mirai::mirai()` or `httr2::req_perform_promise()`.
- Never call `Sys.sleep()`. Use `later::later()`.
- Send the same event to many clients with `event_channel()`, not a loop.

## Choose a reference

- `references/requests.md`: forms, files, cookies, formats, errors, CORS, and OpenAPI documentation.
- `references/sessions.md`: passwords, `add_oidc()`, the session key, and how to end access.
- `references/streams.md`: server-sent events, channels, chunks, WebSockets, and slow work.
- `references/testing.md`: test handlers and whole apps.
- `references/deploy.md`: `serve()`, `launch_server()`, `_server.yml`, and options.
- `references/ai.md`: chat with a language model, get data from text, and serve MCP tools.
- `references/other-frameworks.md`: Shiny, plumber2, fiery, ambiorix, and httpuv.

There are complete apps in `system.file("examples", package = "doorbell")`.
Read the one closest to the task first.
See `?route`, `?request`, and `?response` for every argument.

## Mistakes to avoid

- `route_get("/users/:id", ...)` and `"/*"` are not patterns. Write `{id}` and `{*rest}`.
- `\(id)` as a handler fails. Write `\(req) req$params$id`.
- `req$header` without parentheses is a function, not a value.
- `serve()` prints the routes and the address, and blocks until Ctrl-C.
  If `serve(block = FALSE)` is the last line of a script, the app ends at once.
- With `host = "127.0.0.1"`, the default, you can connect from the same computer only.
  Use `"0.0.0.0"` in a container.
- Never send a request to your own server with `curl::curl_fetch_memory()` or `httr2::req_perform()` in the same process, because it never ends.
  See `references/testing.md`.
- `route_static()` serves every file in the folder, including `.Renviron`.
  Give it a folder with public files only.
- With `sprintf("<p>%s</p>", name)`, visitors can write HTML in your page.
  Build pages with htmltools tags, which escape text.
