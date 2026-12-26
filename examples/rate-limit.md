# rate-limit.R

Limit how often each client can call a slow route: ten requests a minute.

```r
# Limit how often each client can call a slow route: ten requests a minute.
#
#   Rscript -e 'source(system.file("examples/rate-limit.R", package = "doorbell"))'
#
#   for i in $(seq 12); do curl -i localhost:8080/simulate; done

library(doorbell)

# Returns a layer. Each call has its own counts, so that two routes can have
# different limits.
limit_requests <- function(max, seconds) {
  counts <- list()
  resets_at <- 0

  function(req) {
    now <- as.numeric(Sys.time())
    if (now >= resets_at) {
      counts <<- list()
      resets_at <<- now + seconds
    }
    # Behind a proxy, every request has the address of the proxy. Count by the
    # user or the API key there.
    client <- req$remote_addr()
    count <- (counts[[client]] %||% 0) + 1
    counts[[client]] <<- count
    if (count > max) {
      response(list(error = "Too many requests"), status = 429L) |>
        set_header("Retry-After", as.character(ceiling(resets_at - now)))
    }
  }
}

simulate <- function() {
  list(mean = mean(rnorm(1e6)))
}

app <- router() |>
  route_get("/health", "ok") |>
  route_get("/simulate", simulate, layers = list(limit_requests(10, 60)))

serve(app, port = 8080)
```

