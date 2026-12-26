# Let a package answer with live pages

For packages such as 'chime', whose pages stay connected to R. An app
doesn't call this.

## Usage

``` r
register_pages(path, routes, wrap)
```

## Arguments

- path:

  String. Where the routes start, such as `"/_chime"`.

- routes:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- wrap:

  Function with the arguments `handler` and `route`. It returns a
  function that receives a
  [request](https://josiahparry.github.io/doorbell/reference/request.md)
  and passes it to `handler()`. `route` is a list:

  - `state` has the values from
    [`add_state()`](https://josiahparry.github.io/doorbell/reference/add_state.md).

  - `check(req, page)` runs the layers of the route for `req`, a later
    request of the page that `page` asked for. It returns `NULL`, a
    response that refuses the request, or a promise of one of them.

## Value

`NULL`, invisibly.

## Details

`wrap()` replaces the handler of each `GET` route, except those with a
`cache`. The new handler returns what the old one returned, or a
response in its place. It runs on every request, so keep it short. Every
server also answers the routes in `routes`.

Call it in `.onLoad()`. It applies to servers that start afterward.
