# doorbell <img src="man/figures/logo.svg" align="right" height="139" alt="" />

A fast async web server for R.
Build a full-stack application with WebSockets, server-sent events, streaming, caching, and more.

Or run your Shiny, plumber2, fiery, or ambiorix app on doorbell without changing it.

## Installation

You need [Rust](https://rustup.rs) 1.85 or later.

```r
pak::pak("JosiahParry/doorbell")
```

## Write an app

```r
library(doorbell)

find_penguins <- function(req) {
  penguins[penguins$species == req$params$species, ]
}

router() |>
  route_get("/", "Hello") |>
  route_get("/penguins/{species}", find_penguins) |>
  route_post("/mean", \(req) list(mean = mean(req$body$body_mass))) |>
  serve(port = 8080)
```

```sh
curl localhost:8080/mean -H 'content-type: application/json' -d '{"body_mass":[3750,3800,3250]}'
#> {"mean":3600.0}
```

Return a list or data frame to send JSON, and a string to send text.

## Wait without blocking

Write a handler with `coro::async()`, or return a promise.
Here, you can send other responses while you fit a model in another process:

```r
fit_model <- coro::async(function() {
  fit <- await(mirai::mirai(lm(body_mass ~ flipper_len, penguins)))
  as.list(coef(fit))
})

router() |>
  route_get("/model", fit_model)
```

## Send live updates

Publish an event once to send it to every connected browser:

```r
sightings <- event_channel()

server <- router() |>
  route_get("/sightings", sightings) |>
  serve(port = 8080, block = FALSE)

sightings$publish(list(species = "Gentoo", body_mass = 5000))
```

Use [streams](https://josiahparry.github.io/doorbell/articles/streams.html) for one client, and [WebSockets](https://josiahparry.github.io/doorbell/articles/websockets.html) for messages in both directions.

## Protect routes

Add a layer to check requests to every route below it:

```r
check_token <- function(req) {
  if (!identical(req$header("authorization"), "Bearer secret")) {
    abort_request(401L)
  }
}

router() |>
  route_get("/health", "ok") |>
  add_layer(check_token) |>
  route_get("/penguins", \() penguins)
```

To sign people in, use [sessions or OpenID Connect](https://josiahparry.github.io/doorbell/articles/sessions.html).

## Document routes and offer them to AI models

```r
router() |>
  #' Find penguins of one species
  #'
  #' @param species "Gentoo" # Adelie, Chinstrap or Gentoo
  #' @returns head(penguins, 1)
  #' @tool
  route_get("/penguins/{species}", find_penguins) |>
  add_openapi("Penguins") |>
  add_mcp("Penguins")
```

Read about the route at `/docs`, or call it as a tool from an MCP client at `/mcp`.

## Run an app you already have

```r
doorbell::mask_shiny()
shiny::runApp("my-app")
```

Use `mask_plumber2()`, `mask_fiery()`, or `mask_ambiorix()` for the others.

## Speed

Requests per second on an Apple M4 Pro, with 32 connections and one R process:

| Request | httpuv | Same app on doorbell | doorbell router |
| :-- | --: | --: | --: |
| Text from an R function | 26,900 | 47,200 | 111,300 |
| Upload 10 KB | 5,200 | 21,600 | 66,200 |
| Static file | 27,500 | 141,500 | 141,100 |

See the [full comparison](https://github.com/JosiahParry/doorbell/blob/main/bench/README.md) for plumber, plumber2, fiery, and ambiorix, and for the cases where doorbell is slower.

## Learn more

Read the [guides](https://josiahparry.github.io/doorbell/articles/index.html), or start from one of the [example apps](https://github.com/JosiahParry/doorbell/tree/main/inst/examples).
