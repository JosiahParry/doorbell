# Caching and speed

Answer without R where you can, and measure before you change more.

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
For the next minute, doorbell sends a saved copy from memory:

```sh
curl -s -o /dev/null localhost:8080/report
curl -s -o /dev/null -w '%{http_code}\n' --max-time 0.5 localhost:8080/report
#> 200
```

If a hundred clients send the request at the same time, R runs the handler once for all of them.

## What doorbell caches

doorbell caches successful responses to `GET`, one for each path, query string, and `Accept` header.
It doesn't cache a response with a cookie, a `Vary` header for anything but `Accept`, or a `Cache-Control` header of `no-store`, `no-cache`, or `private`.
For a request with an `Authorization` header, R always runs the handler.

Never cache a handler if the answer is different for each visitor, for example because you read a cookie or the session.
Everybody would get the first visitor's page.

With `cache = Inf`, a response stays in memory until you stop the server.
You can't remove a single response, so think about how long you can wait for new data.

## What costs R time

From cheapest to most expensive:

- a fixed value, a file, or a cached response, which Rust sends even while R is busy
- a handler that returns text
- a handler that returns a list or a data frame, which doorbell converts to JSON
- a handler with a slow step, such as a database query, as in [Async work](async.md)

In most apps, your own code is far slower than doorbell.
Measure it with [`profvis`](https://profvis.r-lib.org), and look for work that you repeat in every request, such as reading a file, opening a connection, or loading a package.
Do that once, before `serve()`.

See the [benchmarks](https://github.com/JosiahParry/doorbell/tree/main/bench) in the repository for a comparison with httpuv.

## More than one R process

Handlers run on one core in each R process.
If that isn't enough and you can't use [`mirai()`](async.md), run several copies of the app.
On ricochet, set `max_instances` for that, as in [Deploy an app](deploy.md).

The cache, variables, and event channels are separate in each copy.

## Settings

- Set `options(doorbell.max_body_bytes = 10e6)` to reject larger requests with status 413.
  Do this for any app on the internet, because there is no limit by default.
- Set `options(doorbell.cache_max_bytes = 256e6)` for more memory per cached route than the default 64 MB.
- Set the environment variable `DOORBELL_THREADS` to the number of Rust threads for connections.
  The default is one per core, up to 4.
- Set `DOORBELL_SPIN_US=0` to use less CPU.
  By default, R polls for the next request for 200 microseconds before it sleeps, so responses are a little faster.
