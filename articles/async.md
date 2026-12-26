# Async work

Keep answering while a model fits, a query runs, or another API responds.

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

One request to `/simulate` needs about a second, and so do four at the same time.
`/time` answers at once while they run:

```sh
for i in 1 2 3 4; do curl -s 'localhost:8080/simulate?n=10' -o /dev/null & done
curl -s -o /dev/null -w '%{http_code}\n' --max-time 0.5 localhost:8080/time
#> 200
wait
```

`daemons(4)` starts four more R processes, and `mirai()` runs code in one of them.
It returns a promise, a value that arrives later, and doorbell sends the response when it does.

## What blocks R

R runs one function at a time, so while a handler computes, the others wait:

| In a handler | Blocks R? |
| --- | --- |
| a long computation, `Sys.sleep()`, `DBI::dbGetQuery()`, `httr2::req_perform()` | yes |
| `mirai()` and `httr2::req_perform_promise()` | only while they start |
| cached responses, fixed responses, files, and event delivery | never use R |

You don't have to move a handler that needs a few milliseconds.
Move one that would keep the next visitor waiting too long.
If every visitor gets the same answer, [cache it](caching.md) instead, which is simpler.

## Work in another process

The code in `mirai()` runs in a fresh R process.
It doesn't see your variables or packages, so pass the values it needs, and write `pkg::fun()`.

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

If the code in the other process fails, doorbell treats that as an error in the handler, and `set_error_handler()` applies.

## Call another API

`httr2::req_perform_promise()` waits without blocking R, and needs no other process:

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

httr2 has a function named `response()` too.
After `library(httr2)`, write `doorbell::response()` for the one in doorbell.

## Jobs that need minutes

Browsers and proxies give up on a request after a while.
For a long job, answer at once with an id, keep the result when it arrives, and let the client ask for it or [stream the progress](streams.md).
For work on a schedule, use a [ricochet task](https://docs.ricochet.rs/latest/user/tasks/2-scheduling/).
