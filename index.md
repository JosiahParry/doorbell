# doorbell <img src="man/figures/logo.svg" align="right" height="139" alt="" />

doorbell is a web server for R, written in Rust.
Rust threads match routes, read requests, serve files and cache responses, so R runs only your code.

Use it to:

- build an API or a web app with a small set of functions that you pipe together
- run your Shiny, plumber2, fiery or ambiorix app on a faster server, without changing the app

## Installation

```r
# install.packages("pak")
pak::pak("JosiahParry/doorbell")
```

You need [Rust](https://rustup.rs) 1.85 or later to build the package.

## Write an API

```r
library(doorbell)

router() |>
  route_get("/", "Hello") |>
  route_get("/users/{id}", \(req) list(id = req$params$id)) |>
  route_get("/search", \(req) paste("Results for", req$query$q)) |>
  route_post("/sum", \(req) list(total = sum(req$body$values))) |>
  serve(port = 8080)
```

Give the function an argument `req` to read the request.
Its path parameters are in `req$params`, its query in `req$query`, and its decoded body in `req$body`.
doorbell decodes JSON and form bodies, and turns the lists and data frames you return into JSON.

```sh
curl localhost:8080/sum -H 'content-type: application/json' -d '{"values":[1,2,3]}'
#> {"total":6}
```

Set the status, headers and cookies with a response:

```r
create_user <- function(req) {
  if (is.null(req$body$name)) {
    abort_request(422L, list(error = "`name` is missing"))
  }
  response(req$body, status = 201L) |>
    set_header("Location", "/users/1") |>
    set_cookie("last_user", req$body$name)
}
```

A form can include files.
Each one is a list of `name`, `type` and `content`:

```r
router() |>
  route_post("/files", function(req) {
    report <- req$body$report
    list(name = report$name, bytes = length(report$content))
  }) |>
  serve(port = 8080)
```

```sh
printf 'month,total\nMay,12\n' > sales.csv
curl localhost:8080/files -F report=@sales.csv
#> {"name":"sales.csv","bytes":19}
```

Add `add_openapi("My API")` for a page at `/docs` that documents the routes, and an OpenAPI document for other tools.

## Cache a slow handler

```r
router() |>
  route_get("/report", \() summarise_sales(), cache = 60)
```

With `cache = 60`, R runs the handler at most once a minute.
In between, doorbell sends the saved response.

## Stream events

Use an event channel to send the same message to every connected browser.
You publish it once, and Rust sends the copies.

```r
news <- event_channel()

server <- router() |>
  route_get("/news", news) |>
  serve(port = 8080, block = FALSE)

news$publish("The kettle is on", event = "headline")
news$publish(list(room = "kitchen", cups = 3), event = "order")
```

doorbell sends text as it is, and lists and data frames as JSON.

Use `stream_events()` to send events to one client, `stream_response()` to send a large response in chunks, and `route_websocket()` for WebSocket connections.
To read a large upload in chunks, use `stream_request()`.

## Check requests before a handler runs

`layers` are functions that run in order before a route's handler.
Return `NULL` from a layer to continue, or return a response to send that and skip the handler.

```r
check_token <- function(req) {
  if (!identical(req$header("authorization"), "Bearer secret")) {
    response("Unauthorized", 401L)
  }
}

router() |>
  route_static("/", "www") |>
  route_get("/report", \() mtcars, layers = list(check_token)) |>
  serve()
```

Use `set_error_handler()` to choose what clients get when a handler fails.

## Sign people in

Use `add_sessions()` to store data about a visitor in an encrypted cookie.
Use `add_state()` to pass values such as a database connection to handlers and layers, in `state`.

```r
members_only <- function(req) {
  if (is.null(req$session$user)) redirect("/sign-in")
}

sign_in <- function(req, state) {
  user <- check_password(state$db, req$body$email, req$body$password)
  if (is.null(user)) {
    return(redirect("/sign-in?wrong=1"))
  }
  redirect("/account") |> set_session(user = user[c("id", "name")])
}

account <- function(req) {
  paste("Hello,", req$session$user$name)
}

router() |>
  add_sessions() |>
  add_state(db = db) |>
  route_post("/sign-in", sign_in) |>
  route_post("/sign-out", \() redirect("/") |> clear_session()) |>
  route_get("/account", account, layers = list(members_only)) |>
  serve()
```

You write the page with the form at `/sign-in`, the connection `db`, and `check_password()`.
`sign-in.R` in the examples is a complete app.

In this app, you look the user up once, when they sign in, and store them in the session.
You can't revoke a session, so look the user up again on sensitive routes such as admin pages, in a layer.

`add_oidc()` signs people in with Google, Okta, Keycloak, and other identity providers.

## Run an app you already have

Call one function before you start the app:

```r
doorbell::mask_shiny()
shiny::runApp("my-app")
```

`mask_plumber2()`, `mask_fiery()` and `mask_ambiorix()` do the same for those frameworks.
doorbell implements the functions in httpuv and passes its tests.

## Speed

Requests per second on an Apple M4 Pro, with 32 connections and one R process:

| Request | httpuv | doorbell, same app | doorbell router |
| :-- | --: | --: | --: |
| Text from an R function | 26,900 | 47,200 | 111,300 |
| Read a header in R | 27,100 | 49,100 | 81,000 |
| Upload 10 KB | 5,200 | 21,600 | 66,200 |
| Static file | 27,500 | 141,500 | 141,100 |
| Fixed response, without R | | | 145,000 |

`IMPLS='httpuv doorbell router' sh bench/run.sh` runs these measurements in two modes.
For each server, the table has the faster mode.

The [comparison](https://github.com/JosiahParry/doorbell/blob/main/bench/README.md) runs the same app in plumber, plumber2, fiery, and ambiorix too.
Read there too where doorbell is behind, such as memory.

## Learn more

Read the [guides](https://josiahparry.github.io/doorbell/articles/index.html), from [Get started](https://josiahparry.github.io/doorbell/articles/get-started.html) to [Deploy an app](https://josiahparry.github.io/doorbell/articles/deploy.html).

## Examples

The package includes [complete apps](https://github.com/JosiahParry/doorbell/tree/main/inst/examples): a JSON API, a chat page, WebSocket rooms, streams, layers, sign-in, Shiny, and plumber2.
To run one:

```r
source(system.file("examples/chat.R", package = "doorbell"))
```
