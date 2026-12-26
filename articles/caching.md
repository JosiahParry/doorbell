# Caching and speed

``` r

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

The first request waits two seconds. For the next minute, Rust answers
from memory:

``` sh
curl -s -o /dev/null localhost:8080/report
curl -s -o /dev/null -w '%{http_code}\n' --max-time 0.5 localhost:8080/report
#> 200
```

If a hundred clients ask at the same time, R runs the handler once and
all of them get the answer.

## What doorbell caches

doorbell keeps one response for each path, query string, and `Accept`
header. It keeps only successful responses to `GET`. It doesn’t cache a
response that sets a cookie, varies by a header other than `Accept`, or
has a `Cache-Control` header of `no-store`, `no-cache`, or `private`. A
request with an `Authorization` header always runs the handler.

Never cache a handler that depends on who asks, such as one that reads a
cookie or the session. Everybody would see the page of the first
visitor.

`cache = Inf` keeps a response until the server stops. There is no way
to remove one entry, so choose a time that you can wait for new data.

## What costs R time

From cheapest to most expensive:

- a fixed value, a file, or a cached response, which Rust sends even
  while R is busy
- a handler that returns text
- a handler that returns a list or a data frame, which becomes JSON
- a handler that waits, for example for a database, as in [Async
  work](https://josiahparry.github.io/doorbell/articles/async.md)

For most apps, your own code needs far more time than doorbell does.
Measure it with [`profvis`](https://profvis.r-lib.org), and look for
repeated work: a file read, a connection opened, or a package loaded in
every request. Do that once, before
[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md).

The
[benchmarks](https://github.com/JosiahParry/doorbell/tree/main/bench) in
the repository compare doorbell with httpuv.

## More than one R process

One R process uses one core for handlers. If handlers compute and
[`mirai()`](https://josiahparry.github.io/doorbell/articles/async.md)
doesn’t fit, run several copies of the app. On ricochet, `max_instances`
does that, as [Deploy an
app](https://josiahparry.github.io/doorbell/articles/deploy.md) shows.

Each copy has its own cache, variables, and event channels.

## Settings

- `options(doorbell.max_body_bytes = 10e6)` refuses larger requests with
  status 413. Set it for an app on the internet, because the default is
  no limit.
- `options(doorbell.cache_max_bytes = 256e6)` gives each cached route
  more memory than the default 64 MB.
- The environment variable `DOORBELL_THREADS` sets the number of Rust
  threads that serve connections. The default is one for each core, up
  to 4.
- `DOORBELL_SPIN_US=0` lets R sleep at once when no request waits. By
  default, R looks for the next request for 200 microseconds first,
  which uses more CPU and answers sooner.
