# Document an API

Use `add_openapi()` to serve an OpenAPI 3.1 document of the routes, and a page to
read it, made with [Scalar](https://scalar.com). Routes that you add later are
included.

## Usage

``` r
add_openapi(
  router,
  title,
  version = "0.1.0",
  path = "/openapi.json",
  page = "/docs",
  layers = list(),
  ...
)
```

## Arguments

|           |                                                             |
|-----------|-------------------------------------------------------------|
| `router`  | A [`router()`](router.md).                                |
| `title`   | String. The name of the API.                                |
| `version` | String. The version of the API.                             |
| `path`    | String. Where to serve the document.                        |
| `page`    | String. Where to serve the page, or `NULL` for no page.     |
| `layers`  | List of functions to call before both, such as a check that 
             somebody is signed in.                                       |
| `...`     | Other fields of the document, such as `servers`.            |

## Details

The document contains the method, the path and the path parameters of every
[`route()`](route.md). The summary is the name of the handler: `list_tasks` is "List
tasks". Files, WebSockets and [`route_fallback()`](route_fallback.md) aren't in it. Use
`docs = FALSE` to leave out a route.

## Value

The router.

## Comments

Write a comment that starts with `⁠#'⁠` directly above a route to describe it.
Write the summary in the first paragraph, then the description, in Markdown, then
the tags:

- `⁠@param id 1L⁠`: a path parameter

- `⁠@query n 10L⁠`: a query parameter

- `⁠@body list(name = "Ann")⁠`: an example of `req$body`

- `⁠@returns mtcars⁠`: an example of what the handler returns. The status is 200,
  unless you write another one, as in `⁠@returns 201 mtcars⁠`.

- `⁠@error 404 "No such car"⁠`: an error status, and an example of the response

- `⁠@tag name⁠`: the group to show the route in. By default, this is the path from
  [`nest_router()`](nest_router.md).

- `⁠@deprecated⁠`, and other fields of an OpenAPI operation, such as
  `⁠@operationId "list_cars"⁠`

- `⁠@tool⁠`: a tool for language models. See [`add_mcp()`](add_mcp.md).

Write each value as an example in R code. The type is that of the example: `1L` is
an integer, `1` is a number, and a data frame is an array of objects. Describe the
value after `⁠#⁠`. Requests and responses aren't checked against the comment.

Lists and data frames are JSON, and strings are plain text. For another content
type, use `⁠@body("text/csv")⁠`, `⁠@returns("image/png")⁠` or
`⁠@error("text/html") 404⁠`. The example is optional there. To document several types
for one status, write a line for each.

The comments are read from your file when you start the server with `Rscript`,
`source()` or [`launch_server()`](launch_server.md). Comments on routes that you paste into the
console are ignored, with a warning if possible.

In a package, write `⁠#*⁠` instead of `⁠#'⁠`, which 'roxygen2' reads, and add
`KeepSource: yes` to `DESCRIPTION`.

## The page

You need an internet connection to load Scalar on the page, but not for the
document.

## Examples

``` r
list_cars <- function(req) {
  head(mtcars, as.integer(req$query$n %||% "10"))
}

router() |>
  #' List cars
  #'
  #' @query n 2L # How many cars to return
  #' @returns head(mtcars, 2)
  route_get("/cars", list_cars) |>
  add_openapi("Cars")
```
