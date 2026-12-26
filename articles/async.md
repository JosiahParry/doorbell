# Async work

Respond to other requests while you fit a model, query a database, or call another API.

```r
library(doorbell)
library(mirai)

daemons(4)

simulate <- function(req) {
  n <- as.numeric(req$query$n %||% "1000")
  mirai(
    {
      Sys.sleep(1)
      list(mean = mean(rnorm(n)))
    },
    n = n
  )
}

app <- router() |>
  route_get("/simulate", simulate) |>
  route_get("/time", \() format(Sys.time()))

serve(app, port = 8080)
```

One request to `/simulate` is done in about a second, and so are four at the same time.
You can still use `/time` while they run:

```sh
for i in 1 2 3 4; do curl -s 'localhost:8080/simulate?n=10' -o /dev/null & done
curl -s -o /dev/null -w '%{http_code}\n' --max-time 0.5 localhost:8080/time
#> 200
wait
```

`daemons(4)` starts four more R processes, and `mirai()` runs code in one of them.
`mirai()` returns a promise, and doorbell sends the response when the value is ready.

## What blocks R

R runs one function at a time, so a slow handler delays all the others:

| In a handler | Blocks R? |
| --- | --- |
| a long computation, `Sys.sleep()`, `DBI::dbGetQuery()`, `httr2::req_perform()` | yes |
| `mirai()` and `httr2::req_perform_promise()` | only while they start |
| cached responses, fixed responses, files, and event delivery | never use R |

If a handler is done in a few milliseconds, leave it as it is.
If it is slow enough to delay other visitors, move the work out of R.
If the answer is the same for every visitor, [cache it](caching.md) instead, which is simpler.

## Work in another process

The code in `mirai()` runs in a fresh R process.
Your variables and packages aren't there, so pass the values you use, and write `pkg::fun()`.

You can't pass a database connection to another process, so open one there.

Load large objects once for each process with `everywhere()`:

```r
everywhere(model <<- lm(mpg ~ wt, mtcars))

predict_mpg <- function(req) {
  mirai(
    round(predict(model, data.frame(wt = wt)), 1),
    wt = as.numeric(req$query$wt)
  )
}

router() |>
  route_get("/mpg", predict_mpg) |>
  serve(port = 8080)
```

```sh
curl 'localhost:8080/mpg?wt=3'
#> 21.3
```

## Change the value when it arrives

Use `promises::then()`:

```r
summarise_later <- function() {
  mirai(rnorm(100)) |>
    promises::then(\(x) list(n = length(x), mean = mean(x)))
}
```

Errors in the other process count as errors in the handler, so `set_error_handler()` applies to them too.

## Call another API

Use `httr2::req_perform_promise()` to call another API without blocking R or starting another process:

```r
library(httr2)

show_repo <- function() {
  request("https://api.github.com/repos/r-lib/httr2") |>
    req_perform_promise() |>
    promises::then(\(resp) list(status = resp_status(resp)))
}

router() |>
  route_get("/repo", show_repo) |>
  serve(port = 8080)
```

```sh
curl localhost:8080/repo
#> {"status":200}
```

httr2 also exports a function named `response()`.
After `library(httr2)`, write `doorbell::response()` for the one in doorbell.

## Jobs that run for minutes

A request that runs for minutes often ends with a timeout in the browser or the proxy.
For a long job, send an id at once, and store the result when it is ready.
Then add a route for the result, or [stream the progress](streams.md).

For work on a schedule, use a [ricochet task](https://docs.ricochet.rs/latest/user/tasks/2-scheduling/).
