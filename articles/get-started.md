# Get started

Write an app, run it, and send it requests.

[Install doorbell](../index.md#installation) first.
You need R 4.4 or later for the guides, because the code uses `%||%`.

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

Run it with `Rscript app.R`, and leave it running.
In another terminal, send requests:

```sh
curl localhost:8080/hello/ann
#> Hello, ann
curl localhost:8080/sum -H 'content-type: application/json' -d '{"values": [1, 2, 3]}'
#> {"total":6}
```

Press Ctrl+C to stop the server.

## Read the app

- `router()` starts an app.
- `route_get()` and `route_post()` add a path and the value to send for it.
  If the value is a function, doorbell calls it and sends the result.
- `req` is the request.
  Leave it out if you don't use it, as in `\() head(mtcars, 2)`.
- `serve()` starts the server.

doorbell sends strings as text, and lists and data frames as JSON.

## Work in the console

`serve()` prints the routes and the address, and opens the app in your browser.
It runs until you press Ctrl-C.
After you change a handler, press Ctrl-C and call `serve()` again.

To use the console while the server runs, set `block = FALSE`.
The server then responds whenever R is idle.
Keep the result, so that you can stop the server:

```r
server <- serve(app, port = 8080, block = FALSE)
server$stop()
```

## How doorbell uses R

Rust threads accept connections, match routes, and decode requests.
R runs only your functions, one at a time.
doorbell sends fixed values such as `"The server works"`, files, and cached responses without R, even while R is busy.

If one function runs for five seconds, no other function can run until it is done.
See [Async work](async.md) and [Caching and speed](caching.md) for ways around that.

## Where to go next

- [Routing and requests](routing.md) for paths, queries, and bodies
- [Responses and errors](responses.md) for status codes and headers
- [Coming from plumber](from-plumber.md) if you have an API already
- [Deploy an app](deploy.md) to put it on a server
