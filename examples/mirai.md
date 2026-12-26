# mirai.R

Slow work in other R processes. R answers other requests while they compute.

```r
# Slow work in other R processes. R answers other requests while they compute.
#
#   Rscript -e 'source(system.file("examples/mirai.R", package = "doorbell"))'
#
# Ask for a slow result, and for the time while you wait for it:
#
#   curl 'localhost:8080/bootstrap?times=20000' &
#   curl localhost:8080/time
#
# The packages: install.packages("mirai").

library(doorbell)

# Two processes compute at once. mirai queues what comes after that.
mirai::daemons(2)

bootstrap_slope <- function(times) {
  slopes <- replicate(times, {
    rows <- sample(nrow(mtcars), replace = TRUE)
    coef(lm(mpg ~ wt, data = mtcars[rows, ]))[["wt"]]
  })
  list(
    slope = mean(slopes),
    low = quantile(slopes, 0.025, names = FALSE),
    high = quantile(slopes, 0.975, names = FALSE)
  )
}

# mirai() returns at once with a promise, and doorbell sends the result later.
# The other process sees only what you pass to it.
run_bootstrap <- function(req) {
  times <- suppressWarnings(as.integer(req$query$times %||% "1000"))
  if (length(times) != 1 || !times %in% 1:50000) {
    abort_request(400L, list(error = "`times` must be from 1 to 50000"))
  }
  mirai::mirai(
    bootstrap_slope(times),
    bootstrap_slope = bootstrap_slope,
    times = times
  )
}

app <- router() |>
  route_get("/bootstrap", run_bootstrap) |>
  route_get("/time", \() format(Sys.time()))

serve(app, port = 8080)
```

