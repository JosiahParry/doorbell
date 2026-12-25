---
name: doorbell
description: >
  Build and test web apps and HTTP APIs in R with the doorbell package. Use when
  code calls library(doorbell), router(), route_get(), serve(), event_channel()
  or mask_shiny(), or when someone wants a fast R API, server-sent events,
  WebSockets, or to run Shiny, plumber2, fiery or ambiorix on a faster server.
---

# doorbell

doorbell is an HTTP and WebSocket server for R. Rust threads match routes, serve files, cache responses, and deliver events.
R runs only handlers, one at a time.

## Start with this

```r
library(doorbell)

app <- router() |>
  route_get("/health", "ok") |>
  route_get("/users/{id}", \(id) list(id = id)) |>
  route_post("/users", \(body) respond_json(body, status = 201L))

serve(app, port = 8080)
```

## Handlers

A handler gets the arguments it names.
`route_get()` rejects an unknown argument that has no default.

| Argument | Value |
| --- | --- |
| a `{name}` in the path | string |
| `query` | named list, where a repeated key gives a longer vector |
| `body` | decoded JSON or form, a string for text, otherwise raw. A file in a form is a list of `name`, `type`, and `content` |
| `params` | named list of every path parameter |
| `req` | the request: `req$header("x")`, `req$cookies()`, `req$method()` |

Path and query values are strings.
Convert and check them.

| Return value | Response |
| --- | --- |
| string | text |
| list, data frame, number | JSON, with length-one vectors as scalars |
| `NULL` | empty 204 |
| htmltools tags | HTML |
| promise | the resolved value |
| `respond()`, `respond_json()`, `respond_html()`, `respond_file()`, `redirect()` | as built |
| `stream_response()`, `stream_events()` | a stream |

- Wrap a value in `I()` to keep a length-one vector as a JSON array.
- Stop with `abort_request(404L, list(error = "No such user"))`.
- An error in a handler sends a plain 500 without the message.
  Add `on_error(\(error) ...)` to send your own.
- Change responses with `set_header()`, `set_cookie()` and `delete_cookie()`.

## Keep work off R

R handles one request at a time, so a slow handler delays the others.

- Give a value instead of a function for a constant response: `route_get("/health", "ok")`.
- Cache handlers that don't depend on the user: `route_get("/report", make_report, cache = 60)`.
  Don't cache a handler that reads cookies.
- Serve files with `route_static("/assets", "www")`.
- Return a promise, for example from mirai, for slow work.
- Broadcast with `event_channel()`, not a loop over clients.

## Hooks, context and sessions

A function receives the arguments it names.
Besides `req`, `params`, `query` and `body`, those are the values from `add_context()`, and `session` after `add_sessions()`.

```r
current_user <- function(session) find_user(session$user_id)

members_only <- function(user) {
  if (is.null(user)) redirect("/sign-in")
}

members <- router() |>
  on_request(members_only) |>
  route_get("/", \(user) paste("Hello,", user$name))

app <- router() |>
  add_sessions() |>
  add_context(user = current_user, db = pool) |>
  route_post("/sign-in", sign_in) |>
  route_post("/sign-out", \() redirect("/") |> clear_session()) |>
  nest_router("/account", members) |>
  on_response(\(response) set_header(response, "X-Frame-Options", "DENY"))
```

- An `on_request()` function returns `NULL` to continue, or a response to stop.
  Any other value is an error, so a wrong check never lets a request through.
- An `on_response()` function names `response`, and returns another one or `NULL`.
  It also sees errors and refusals.
- An `on_error()` function names `error` and returns what a handler can.
- `add_context()` calls a function at most once per request, and only if something names its value.
  It waits for promises.
- `redirect("/") |> set_session(user_id = 7)` signs in.
  Store an id and look the user up in `add_context()`, so that you can remove access.
- `on_request()` also guards WebSockets and event channels.
  doorbell sends cached routes and static files without calling R, so `serve()` refuses them in a router with `on_request()`.
  Put them in the outer router.
- Check passwords with `sodium::password_verify()`.
  Set `DOORBELL_SESSION_KEY` to a key from `create_session_key()`.

## Streams and WebSockets

```r
news <- event_channel()

app <- router() |>
  route_get("/news", news) |>
  route_get("/clock", \() stream_events(\(stream) {
    tick <- function() {
      if (stream$is_open()) {
        stream$send(format(Sys.time()), event = "tick")
        later::later(tick, 1)
      }
    }
    tick()
  })) |>
  route_websocket("/echo", \(ws) {
    ws$onMessage(\(binary, message) ws$send(message))
  })

news$publish("The kettle is on", event = "headline")
```

A page on any site can open a WebSocket to your server.
If the handler trusts a cookie, set `origins = "https://example.com"` in `route_websocket()`.
Check `ws$buffered()` or `stream$buffered()` before you send a lot to a slow client.

Never loop with `Sys.sleep()` in a stream, because it blocks every other request.
Schedule the next write with `later::later()`.

## Test an app

```r
server <- serve(app, port = 0, block = FALSE)
on.exit(server$stop())
```

The server answers when R is idle or in `later::run_now()`.
A blocking client such as `curl::curl_fetch_memory()` in the same process never returns from a route that calls R. Send requests with `curl::curl_fetch_multi()` and run the event loop, or start the server in `callr::r_bg()`.

## Existing frameworks

Call `mask_shiny()`, `mask_plumber2()`, `mask_fiery()` or `mask_ambiorix()` before you start the app.
`mask_shiny(cache_page = 60)` caches the page when `ui` doesn't read the request.
For plumber2, add `api_cache()`, `api_respond()` and `api_channel()` to the API, or use the `@cache 60` and `@sse` tags.

## Mistakes to avoid

- `serve(block = FALSE)` at the end of a script lets R exit at once.
  The default blocks outside an interactive session.
- `host = "127.0.0.1"` accepts only local connections.
  Use `"0.0.0.0"` in a container.
- An open route path such as `"/{*rest}"` needs `{*name}`, not `*`.

Complete apps: `system.file("examples", package = "doorbell")`.
