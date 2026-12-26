# plumber2.R

An ordinary plumber2 API on doorbell, with a cached route and a stream.

```r
# An ordinary plumber2 API on doorbell, with a cached route and a stream.
#
#   Rscript -e 'source(system.file("examples/plumber2.R", package = "doorbell"))'
#
#   curl localhost:8080/cars
#   curl -N localhost:8080/count

library(plumber2)
library(doorbell)

mask_plumber2()

count_to_three <- handle_events(function(stream) {
  for (i in 1:3) {
    stream$send(i)
  }
  stream$close()
})

app <- api() |>
  api_get("/cars", \() mtcars) |>
  api_cache("GET", "/cars", seconds = 60) |>
  api_get("/count", count_to_three)

api_run(app, port = 8080)
```

