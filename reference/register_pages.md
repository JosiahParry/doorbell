# Let a package answer with live pages

For packages such as 'chime', whose pages stay connected to R. An app doesn't
call this.

## Usage

``` r
register_pages(path, routes, wrap)
```

## Arguments

[TABLE]

## Details

`wrap()` replaces the handler of each `GET` route, except those with a `cache`.
The new handler returns what the old one returned, or a response in its place.
It runs on every request, so keep it short. Every server also answers the
routes in `routes`.

Call it in `.onLoad()`. It applies to servers that start afterward.

## Value

`NULL`, invisibly.
