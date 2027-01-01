# doorbell <img src="man/figures/logo.svg" align="right" height="139" alt="" />

A fast async web server for R.

Ding, dong! Doorbell is an ergonomic, performant, and async HTTP and request handling library built for the modern web-stack.
Out of the box, doorbell supports:

- WebSockets
- Server-sent events
- Streaming
- Caching
- Configurable middleware
- Automatic MCP tool registration

While `{doorbell}` has its own API, it can be used as a drop-in replacement for **httpuv** meaning you can run your Shiny, plumber(2), fiery or ambiorix app using doorbell as the backend without an changes.

Additionally, `{doorbell}` extends `{plumber2}` by adding 

- `api_cache()`: cache responses
- `api_channel()`: server-sent events
- `api_respond()`: hard coded responses without calling R

## Installation

To install from source, you will need Rust v1.85 or greater: 

```r
pak::pak("JosiahParry/doorbell")
```

Binaries will be built and published on r-universe soon.

## Basic usage

Doorbell's developer experience is inspired largely by [`{plumber}`'s]() programmatic API and [Axum's]() router and layers.
Fundamentally doorbell creates a HTTP **router** where

- Each **route** is defined by a **path** where the path is it's URL
- Each path's behavior is defined by the route's **handler**
- The object returned from the handler becomes the **response**

The below creates two routes: 

- `/`: which returns `"Hello, world"` 
- `/penguins`: returns JSON of the `penguins` object
```{r}
library(doorbell)

router() |>
  route_get("/", \() "Hello, world!") |>
  route_get("/penguins", \() penguins) |> 
  serve(port = 8080)
```


## Handlers

A handler is a function that takes an incoming **request** and does _something_ with it and returns a response. 
Handlers can take two optional arguments: `req` and `state`.

A path can be fixed—e.g. `/penguins`—or include parameters. 
Parameters are used to vary responses based on what comes in.

::: callout-tip
Responses are automatically converted to json, html, or plain text based on the object type.
Custom responses can be supported via `response()`.
:::

### Path parameters

This example creates a **path parameter** called `species`. 
Our handler extracts it from the `req$params` list and uses it in a `subet()` call.


```{r}
get_species <- function(req) {
  # extract the parameter value
  provided_species <- tolower(req$params$species)
  
  # subset
  subset(penguins, tolower(species) == provided_species)
}

router() |> 
  route_get("/penguins/{species}", get_species) |> 
  serve()
```

You can call this API using `curl`:

```sh
curl localhost:8080/penguins/adelie | jq
```

### Query parameters

Additional **query parameters** can be fetched from the `req`.
For example to support searching based on `island` or `sex` we can do the following: 


```{r}
get_species <- function(req) {
  # extract the parameter value
  provided_species <- tolower(req$params$species)

  
  # subset
  res <- subset(penguins, tolower(species) == provided_species)

  # check for sex query
  if (!is.null(req$query$sex)) {
    res <- subset(res, sex == tolower(req$query$sex))
  }

  # check for island query
  if (!is.null(req$query$island)) {
    res <- subset(res, tolower(island) == tolower(req$query$island))
  }
  res
}

router() |>
  route_get("/penguins/{species}", get_species) |> 
  serve()
```

We can now support requests with multiple parameters like so
```shell
curl localhost:8080/penguins/adelie?island=torgersen&sex=female | jq
```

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

Use [streams](https://josiahparry.github.io/doorbell/reference/stream_response.html) for one client, and [WebSockets](https://josiahparry.github.io/doorbell/reference/route_websocket.html) for messages in both directions.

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

To sign people in, use [sessions](https://josiahparry.github.io/doorbell/reference/add_sessions.html) or [OpenID Connect](https://josiahparry.github.io/doorbell/reference/add_oidc.html).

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

<!-- results -->

| Request | httpuv | doorbell | doorbell::mask_httpuv() | nanonext | plumber2 |
| :-- | --: | --: | --: | --: | --: |
| Text | 20,981 | 118,250 | 54,172 | 25,954 | 2,893 |
| JSON, small list | 20,148 | 87,303 | 47,369 | 24,540 | 2,412 |
| JSON, `mtcars` | 16,151 | 31,194 | 29,850 | 24,794 | 1,029 |
| Path and query parameters | 17,384 | 58,925 | 33,342 | 24,015 | 2,278 |
| POST a JSON body | 5,002 | 34,322 | 34,887 | 21,557 | 1,263 |
| Static file, 10 KB | 35,174 | 141,620 | 141,800 | 80,626 | 35,216 |
| Text, 1 connection | 9,901 | 16,673 | 13,888 | 17,512 | 2,317 |

<!-- /results -->

See the [full comparison](https://github.com/JosiahParry/doorbell/blob/main/bench/README.md) for plumber, plumber2, fiery, and ambiorix, and for the cases where doorbell is slower.

## Learn more

Read the [guides](https://josiahparry.github.io/doorbell/articles/index.html), or start from one of the [example apps](https://github.com/JosiahParry/doorbell/tree/main/inst/examples).
