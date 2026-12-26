# predict.R

Predictions from a model as a JSON API. R fits the model once, when the app starts, and checks every request before it predicts.

```r
# Predictions from a model as a JSON API. R fits the model once, when the app
# starts, and checks every request before it predicts.
#
#   Rscript -e 'source(system.file("examples/predict.R", package = "doorbell"))'
#
#   curl localhost:8080/predict -H 'content-type: application/json' \
#     -d '{"wt": 2.6, "hp": 110}'
#   curl localhost:8080/predict -H 'content-type: application/json' \
#     -d '[{"wt": 2.6, "hp": 110}, {"wt": 3.4, "hp": 180}]'
#   curl localhost:8080/model
#
# In an app of your own, load the model from a file: model <- readRDS("model.rds")

library(doorbell)

# doorbell rejects a larger body without calling R.
options(doorbell.max_body_bytes = 1e6)

model <- lm(mpg ~ wt + hp, data = mtcars)
inputs <- c("wt", "hp")

# One car arrives as a list, and an array of cars as a data frame.
read_cars <- function(body) {
  cars <- if (is.list(body)) body[intersect(inputs, names(body))]
  if (length(cars) < length(inputs)) {
    abort_request(422L, list(error = "Send `wt` and `hp` for each car"))
  }
  # Nested arrays arrive as a matrix.
  is_number <- vapply(
    cars,
    \(x) is.numeric(x) && is.null(dim(x)) && !anyNA(x),
    NA
  )
  if (!all(is_number) || length(unique(lengths(cars))) != 1) {
    abort_request(422L, list(error = "`wt` and `hp` must be numbers"))
  }
  as.data.frame(cars)
}

predict_mpg <- function(req) {
  cars <- read_cars(req$body)
  mpg <- predict(model, cars, interval = "prediction")
  data.frame(cars, mpg = mpg[, "fit"], low = mpg[, "lwr"], high = mpg[, "upr"])
}

describe_model <- list(
  formula = deparse(formula(model)),
  inputs = inputs,
  r_squared = summary(model)$r.squared,
  cars = nobs(model)
)

app <- router() |>
  route_get("/model", describe_model) |>
  route_post("/predict", predict_mpg)

serve(app, port = 8080)
```

