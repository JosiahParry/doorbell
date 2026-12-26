# doorbell

doorbell is a web server for R, written in Rust. Rust threads match
routes, read requests, serve files and cache responses, so R runs only
your code.

Use it to:

- build an API or a web app with a small set of functions that you pipe
  together
- run your Shiny, plumber2, fiery or ambiorix app on a faster server,
  without changing the app

## Installation

``` r

# install.packages("pak")
pak::pak("JosiahParry/doorbell")
```

You need [Rust](https://rustup.rs) 1.85 or later to build the package.

## Write an API

``` r

library(doorbell)

router() |>
  route_get("/", "Hello") |>
  route_get("/users/{id}", \(id) list(id = id)) |>
  route_get("/search", \(query) paste("Results for", query$q)) |>
  route_post("/sum", \(body) list(total = sum(body$values))) |>
  serve(port = 8080)
```

A handler receives the arguments it names: a path parameter such as
`id`, or `query`, `body`, `params` and `req`. doorbell decodes JSON and
form bodies, and turns the lists and data frames you return into JSON.

``` sh
curl localhost:8080/sum -H 'content-type: application/json' -d '{"values":[1,2,3]}'
#> {"total":6}
```

Set the status, headers and cookies with a response:

``` r

create_user <- function(body) {
  if (is.null(body$name)) {
    abort_request(422L, list(error = "`name` is missing"))
  }
  respond_json(body, status = 201L) |>
    set_header("Location", "/users/1") |>
    set_cookie("last_user", body$name)
}
```

A form can carry files. Each one is a list of `name`, `type` and
`content`:

``` r

router() |>
  route_post("/files", function(body) {
    list(name = body$report$name, bytes = length(body$report$content))
  })
```

``` sh
curl localhost:8080/files -F report=@sales.csv
#> {"name":"sales.csv","bytes":2048}
```

## Cache a slow handler

``` r

router() |>
  route_get("/report", \() summarise_sales(), cache = 60)
```

R runs the handler once a minute, however many clients ask. Rust answers
everyone else from memory.

## Stream events

An event channel sends each message to every connected browser. R
publishes once, and Rust delivers it.

``` r

news <- event_channel()

server <- router() |>
  route_get("/news", news) |>
  serve(port = 8080, block = FALSE)

news$publish("The kettle is on", event = "headline")
news$publish(list(room = "kitchen", cups = 3), event = "order")
```

Text stays text, and other objects become JSON.

[`stream_events()`](https://josiahparry.github.io/doorbell/reference/stream_events.md)
sends events to one client,
[`stream_response()`](https://josiahparry.github.io/doorbell/reference/stream_response.md)
sends a large response in chunks, and
[`route_websocket()`](https://josiahparry.github.io/doorbell/reference/route_websocket.md)
accepts WebSocket connections.

## Check requests before a handler runs

`on_request()` runs a function before every handler in a router. Return
a response to send it and skip the handler, or `NULL` to continue.

``` r

check_token <- function(req) {
  if (!identical(req$header("authorization"), "Bearer secret")) {
    respond("Unauthorized", 401L)
  }
}

admin <- router() |>
  on_request(check_token) |>
  route_get("/report", \() mtcars)

router() |>
  route_static("/", "www") |>
  nest_router("/admin", admin) |>
  serve()
```

`on_response()` changes or logs responses, and `on_error()` answers when
a handler fails.

## Sign people in

`add_context()` names a value that handlers can ask for.
[`add_sessions()`](https://josiahparry.github.io/doorbell/reference/add_sessions.md)
remembers a visitor in an encrypted cookie.

``` r

current_user <- function(session) find_user(session$user_id)

members_only <- function(user) {
  if (is.null(user)) redirect("/sign-in")
}

sign_in <- function(body) {
  user <- check_password(body$email, body$password)
  if (is.null(user)) {
    return(redirect("/sign-in?wrong=1"))
  }
  redirect("/account") |> set_session(user_id = user$id)
}

account <- router() |>
  on_request(members_only) |>
  route_get("/", \(user) paste("Hello,", user$name))

router() |>
  add_sessions() |>
  add_context(user = current_user) |>
  route_post("/sign-in", sign_in) |>
  route_post("/sign-out", \() redirect("/") |> clear_session()) |>
  nest_router("/account", account) |>
  serve()
```

`find_user()` and `check_password()` are yours to write. `sign-in.R` in
the examples is a complete app.

## Run an app you already have

Call one function before you start the app:

``` r

doorbell::mask_shiny()
shiny::runApp("my-app")
```

[`mask_plumber2()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md),
[`mask_fiery()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
and
[`mask_ambiorix()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
do the same for those frameworks. doorbell implements the functions in
httpuv and passes its tests.

## Speed

Requests per second on an Apple M4 Pro, with 32 connections and one R
process:

| Request                 | httpuv | doorbell, same app | doorbell router |
|:------------------------|-------:|-------------------:|----------------:|
| Text from an R function | 23,900 |             46,600 |          82,300 |
| Read a header in R      | 24,400 |             46,900 |          64,600 |
| Upload 10 KB            |  4,700 |             22,200 |          64,900 |
| Static file             | 25,000 |            136,400 |         138,700 |
| Cached response         |        |                    |         135,400 |

`bench/run.sh` runs these measurements.

## Examples

The package includes [complete
apps](https://github.com/JosiahParry/doorbell/tree/main/inst/examples):
a JSON API, a chat page, WebSocket rooms, streams, hooks, sign-in,
Shiny, and plumber2. To run one:

``` r

source(system.file("examples/chat.R", package = "doorbell"))
```
