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

You get a response from `/simulate` in about a second, even if you send four requests at once.
You can still use `/time` while you wait:

```sh
for i in 1 2 3 4; do curl -s 'localhost:8080/simulate?n=10' -o /dev/null & done
curl -s -o /dev/null -w '%{http_code}\n' --max-time 0.5 localhost:8080/time
#> 200
wait
```

Call `daemons(4)` to start four more R processes, and `mirai()` to run code in one of them.
Return the promise from `mirai()` to send its value when it is ready.

## What blocks R

R can run only one function at a time, so all other handlers have to wait for a slow one:

| In a handler | Blocks R? |
| --- | --- |
| a long computation, `Sys.sleep()`, `DBI::dbGetQuery()`, `httr2::req_perform()` | yes |
| `mirai()` and `httr2::req_perform_promise()` | only while they start |
| cached responses, fixed responses, files, and event delivery | no |

Leave a handler as it is if it is done in a few milliseconds.
If the answer is the same for every visitor, [cache it](caching.md).
Otherwise, move slow work out of R.

## Work in another process

You can't use your variables, packages, or database connections in the other process.
Pass the values you need, write `pkg::fun()`, and open connections there.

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

Use `set_error_handler()` for errors in the other process too.

## Call another API

Use `httr2::req_perform_promise()` to call another API without blocking R:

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

After `library(httr2)`, write `doorbell::response()`, because httr2 also has a `response()`.

## Jobs that run for minutes

Don't wait for minutes in one request, because of timeouts in browsers and proxies.
Send an id at once, and store the result when it is ready.
Then add a route for the result, or [stream the progress](streams.md).

For work on a schedule, use a [ricochet task](https://docs.ricochet.rs/latest/user/tasks/2-scheduling/).
