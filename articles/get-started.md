# Get started

Write an app, run it, and send it requests.

[Install doorbell](../index.md#installation) first.
You need R 4.4 or later for the guides.

Save this as `app.R`:

```r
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

Run it with `Rscript app.R`.
In another terminal, send requests:

```sh
curl localhost:8080/hello/ann
#> Hello, ann
curl localhost:8080/sum -H 'content-type: application/json' -d '{"values": [1, 2, 3]}'
#> {"total":6}
```

Press Ctrl-C to stop the server.

## Read the app

- Create an app with `router()`.
- Add a path and its response with `route_get()` or `route_post()`.
  Pass a function to compute the response for each request.
- Read the request from `req`, or leave the argument out.
- Start the server with `serve()`.

Return a string to send text, and a list or data frame to send JSON.

## Work in the console

Call `serve()` to print the routes and open the app in your browser.
After you change a handler, press Ctrl-C and call `serve()` again.

To use the console while the server runs, set `block = FALSE`.
Handlers are called only while the console is idle.

```r
server <- serve(app, port = 8080, block = FALSE)
server$stop()
```

## Keep handlers fast

R can run only one handler at a time.
For slow work, see [Async work](async.md) and [Caching and speed](caching.md).

## Where to go next

- [Routing and requests](routing.md) for paths, queries, and bodies
- [Responses and errors](responses.md) for status codes and headers
- [Coming from plumber](from-plumber.md) if you have an API already
- [Deploy an app](deploy.md) to put it on a server
