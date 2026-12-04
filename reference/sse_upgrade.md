# Server-sent events in existing frameworks

`sse_upgrade()` answers the current request with an event stream from
inside any framework running on doorbell (see
[`mask_fiery()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md),
[`mask_plumber2()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)).
`request` is a Rook environment or anything holding one as `$origin`,
such as a reqres request in fiery and plumber2. `setup` works as in
[`sse()`](https://josiahparry.github.io/doorbell/reference/sse.md).
Whatever response the framework sends afterwards is ignored.

## Usage

``` r
sse_upgrade(request, setup)

sse_handler(handler)
```

## Arguments

- request:

  The framework's request object.

- setup:

  A function of one argument, the stream.

- handler:

  A function whose first argument is the stream.

## Value

`sse_upgrade()` returns `TRUE`, invisibly. `sse_handler()` returns a
plumber2 handler.

## Details

`sse_handler()` turns `function(stream, ...)` into a plumber2 handler
that does this. The function is called with the stream plus any of
plumber2's handler arguments it names (`request`, `query`, path
parameters, ...).

With doorbell loaded, plumber2 annotation files can also use the `@sse`
tag:

    #* @get /ticks
    #* @sse
    function(stream) {
      stream$send("hello")
    }
