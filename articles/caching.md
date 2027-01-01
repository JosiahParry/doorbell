# Caching and speed

Send saved responses, and measure before you change more.

```r
library(doorbell)

make_report <- function() {
  Sys.sleep(2)
  list(made_at = format(Sys.time()), rows = nrow(mtcars))
}

app <- router() |>
  route_get("/report", make_report, cache = 60) |>
  route_get("/health", "ok")

serve(app, port = 8080)
```

You wait two seconds for the first response.
For the next minute, you get a saved copy:

```sh
curl -s -o /dev/null localhost:8080/report
curl -s -o /dev/null -w '%{http_code}\n' --max-time 0.5 localhost:8080/report
#> 200
```

If a hundred clients send the request at the same time, the handler is called once for all of them.

## What is cached

Successful responses to `GET` are cached, one for each path, query string, and `Accept` header.
These responses are never cached:

- responses with a cookie
- responses with a `Vary` header for anything but `Accept`
- responses with a `Cache-Control` header of `no-store`, `no-cache`, or `private`
- responses to requests with an `Authorization` header

Never cache a handler if the answer is different for each visitor.
Everybody would get the first visitor's page.

Use `cache = Inf` to keep a response until you stop the server.
You can't remove a single response from the cache.

## What costs R time

From cheapest to most expensive:

- a fixed value, a file, or a cached response, which you can send while R is busy
- a handler that returns text
- a handler that returns a list or a data frame
- a handler with a slow step, such as a database query, as in [Async work](async.md)

Measure your handlers with [`profvis`](https://profvis.r-lib.org).
Read files, open connections, and load packages once, before `serve()`.

See the [benchmarks](https://github.com/JosiahParry/doorbell/tree/main/bench) for a comparison with other packages.

## More than one R process

You can use one core for handlers in each R process.
If that isn't enough and you can't use [`mirai()`](async.md), run several copies of the app.
On ricochet, set `max_instances`, as in [Deploy an app](deploy.md).

The cache, variables, and event channels are separate in each copy.

## Settings

- Set `options(doorbell.max_body_bytes = 10e6)` to reject larger requests with status 413.
  There is no limit by default, so do this for any app on the internet.
- Set `options(doorbell.cache_max_bytes = 256e6)` for more memory per cached route than the default 64 MB.
- Set the environment variable `DOORBELL_THREADS` to the number of threads for connections.
  The default is one per core, up to 4.
- Set `DOORBELL_SPIN_US=0` to use less CPU, for slightly slower responses.
