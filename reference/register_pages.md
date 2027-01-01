# Add live pages from a package

For packages such as 'chime', whose pages stay connected to R. An app doesn't
call this.

## Usage

``` r
register_pages(path, routes, wrap)
```

## Arguments

[TABLE]

## Details

Use `wrap()` to replace the handler of each `GET` route, except those with a
`cache`. Return what the old handler returned, or a response in its place. The new
handler is called for every request, so keep it short. The routes in `routes` are
added to every server.

Call it in `.onLoad()`. It applies to servers that you start afterward.

## Value

`NULL`, invisibly.
