# A set of routes, built from R and handed to a server when it starts.

A set of routes, built from R and handed to a server when it starts.

## Usage

``` r
HttpRouter
```

## Methods

### Method `channel`

Route `method path` to an event stream: each request subscribes to
`channel` without involving R.

### Method `pass`

In front of an httpuv-style app: cache the app's successful responses to
`method path` for `cache_ttl` seconds.

### Method `handler`

Route `method path` to R handler number `id`. With `cache_ttl > 0`,
successful responses are cached for that many seconds, keyed by path and
query string, in at most `cache_max_bytes`.

### Method `fixed`

Route `method path` to a response that never involves R.

### Method `fallback`

R handler number `id` answers requests no route matched.
