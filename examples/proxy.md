# proxy.R

Call another API without blocking R. The page or program that uses this API never sees the other one, and doorbell remembers each answer for ten minutes.

```r
# Call another API without blocking R. The page or program that uses this API
# never sees the other one, and doorbell remembers each answer for ten minutes.
#
#   Rscript -e 'source(system.file("examples/proxy.R", package = "doorbell"))'
#
#   curl localhost:8080/weather/london
#
# The packages: install.packages("httr2"). The data is from open-meteo.com,
# which needs no key.

library(doorbell)

weather_url <- Sys.getenv(
  "WEATHER_URL",
  "https://api.open-meteo.com/v1/forecast"
)

# Visitors choose from a list. Never let them choose the URL, because then they
# can reach every server that this one can.
cities <- list(
  london = c(51.51, -0.13),
  nairobi = c(-1.29, 36.82),
  seattle = c(47.61, -122.33)
)

read_weather <- function(resp) {
  weather <- yyjsonr::read_json_raw(httr2::resp_body_raw(resp))$current
  list(celsius = weather$temperature_2m, wind_kmh = weather$wind_speed_10m)
}

report_failure <- function(error) {
  message("The weather API failed: ", conditionMessage(error))
  abort_request(502L, list(error = "The weather is not available"))
}

# req_perform_promise() returns at once, and doorbell answers when the promise
# has a value.
get_weather <- function(req) {
  place <- cities[[req$params$city]]
  if (is.null(place)) {
    abort_request(404L, list(error = "No such city", cities = names(cities)))
  }
  httr2::request(weather_url) |>
    httr2::req_url_query(
      latitude = place[[1]],
      longitude = place[[2]],
      current = "temperature_2m,wind_speed_10m"
    ) |>
    httr2::req_timeout(10) |>
    httr2::req_perform_promise() |>
    promises::then(read_weather) |>
    promises::catch(report_failure)
}

app <- router() |>
  route_get("/weather/{city}", get_weather, cache = 600)

serve(app, port = 8080)
```

