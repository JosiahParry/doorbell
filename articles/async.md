# Async work

``` r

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

`/simulate` needs a second. Four of them at the same time also need
about a second, and `/time` answers at once while they run:

``` sh
for i in 1 2 3 4; do curl -s 'localhost:8080/simulate?n=10' -o /dev/null & done
curl -s -o /dev/null -w '%{http_code}\n' --max-time 0.5 localhost:8080/time
#> 200
wait
```

`daemons(4)` starts four more R processes, and
[`mirai()`](https://mirai.r-lib.org/reference/mirai.html) runs code in
one of them. It returns a promise, a value that arrives later, and
doorbell sends the response when it does.

## What blocks R

R runs one function at a time. While a handler computes, the others
wait:

| In a handler | Blocks R? |
|----|----|
| a long computation, [`Sys.sleep()`](https://rdrr.io/r/base/Sys.sleep.html), [`DBI::dbGetQuery()`](https://dbi.r-dbi.org/reference/dbGetQuery.html), [`httr2::req_perform()`](https://httr2.r-lib.org/reference/req_perform.html) | yes |
| [`mirai()`](https://mirai.r-lib.org/reference/mirai.html) and [`httr2::req_perform_promise()`](https://httr2.r-lib.org/reference/req_perform_promise.html) | only while they start |
| cached responses, fixed responses, files, and event delivery | never use R |

A handler that needs a few milliseconds is fine. Move work out of R when
it needs longer than you want the next visitor to wait. If every visitor
gets the same answer, [cache
it](https://josiahparry.github.io/doorbell/articles/caching.md) instead,
which is simpler.

## Work in another process

The code in [`mirai()`](https://mirai.r-lib.org/reference/mirai.html)
runs in a fresh R process. It doesn’t see your variables or packages, so
pass the values it needs, and write `pkg::fun()`.

A database connection can’t move to another process. Open one there.

Load large objects once for each process with
[`everywhere()`](https://mirai.r-lib.org/reference/everywhere.html):

``` r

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

``` sh
curl 'localhost:8080/mpg?wt=3'
#> 21.3
```

## Change the value when it arrives

Use
[`promises::then()`](https://rstudio.github.io/promises/reference/then.html):

``` r

summarise_later <- function() {
  mirai(rnorm(100)) |>
    promises::then(\(x) list(n = length(x), mean = mean(x)))
}
```

An error in the other process becomes an error of the handler, so
[`set_error_handler()`](https://josiahparry.github.io/doorbell/reference/set_error_handler.md)
answers it.

## Call another API

[`httr2::req_perform_promise()`](https://httr2.r-lib.org/reference/req_perform_promise.html)
waits without blocking R, and needs no other process:

``` r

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

``` sh
curl localhost:8080/repo
#> {"status":200}
```

httr2 has a function named
[`response()`](https://josiahparry.github.io/doorbell/reference/response.md)
too. After [`library(httr2)`](https://httr2.r-lib.org), write
[`doorbell::response()`](https://josiahparry.github.io/doorbell/reference/response.md)
for the one in doorbell.

## Jobs that need minutes

Browsers and proxies give up on a request after a while. For a long job,
answer at once with an id, keep the result when it arrives, and let the
client ask for it or [stream the
progress](https://josiahparry.github.io/doorbell/articles/streams.md).
For work on a schedule, use a [ricochet
task](https://docs.ricochet.rs/latest/user/tasks/2-scheduling/).
