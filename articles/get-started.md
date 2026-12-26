# Get started

[Install
doorbell](https://josiahparry.github.io/doorbell/index.html#installation)
first. The guides use `%||%`, which needs R 4.4 or later.

Save this as `app.R`:

``` r

library(doorbell)

greet <- function(req) {
  paste("Hello,", req$params$name)
}

add_up <- function(req) {
  list(total = sum(req$body$values))
}

app <- router() |>
  route_get("/", "The server works") |>
  route_get("/hello/{name}", greet) |>
  route_get("/cars", \() head(mtcars, 2)) |>
  route_post("/sum", add_up)

serve(app, port = 8080)
```

Run it with `Rscript app.R`, and leave it running. In another terminal,
send requests:

``` sh
curl localhost:8080/hello/ann
#> Hello, ann
curl localhost:8080/sum -H 'content-type: application/json' -d '{"values": [1, 2, 3]}'
#> {"total":6}
```

Press Ctrl+C to stop the server.

## Read the app

- [`router()`](https://josiahparry.github.io/doorbell/reference/router.md)
  starts an app.
- [`route_get()`](https://josiahparry.github.io/doorbell/reference/route.md)
  and
  [`route_post()`](https://josiahparry.github.io/doorbell/reference/route.md)
  add a path and what answers it. A function answers with the value it
  returns, and any other value is the answer itself.
- `req` is the request. A handler that doesn’t need it can leave it out,
  as `\() head(mtcars, 2)` does.
- [`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md)
  starts the server.

A string becomes text. Lists and data frames become JSON.

## Work in the console

In an interactive session,
[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md)
opens the app in your browser and returns at once. The server then
answers whenever R is idle. Keep the result, so that you can stop the
server:

``` r

server <- serve(app, port = 8080)
server$stop()
```

After you change a handler, stop the server and call
[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md)
again. In a script,
[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md)
runs until you stop R.

## How doorbell uses R

Rust threads accept connections, match routes, and decode requests. R
runs only your functions, one at a time. A fixed value such as
`"The server works"`, a file, and a cached response never use R, so
doorbell sends them while R is busy.

A function that runs for five seconds delays every other function.
[Async work](https://josiahparry.github.io/doorbell/articles/async.md)
and [Caching and
speed](https://josiahparry.github.io/doorbell/articles/caching.md) show
what to do about it.

## Where to go next

- [Routing and
  requests](https://josiahparry.github.io/doorbell/articles/routing.md)
  for paths, queries, and bodies
- [Responses and
  errors](https://josiahparry.github.io/doorbell/articles/responses.md)
  for status codes and headers
- [Coming from
  plumber](https://josiahparry.github.io/doorbell/articles/from-plumber.md)
  if you have an API already
- [Deploy an
  app](https://josiahparry.github.io/doorbell/articles/deploy.md) to put
  it on a server
