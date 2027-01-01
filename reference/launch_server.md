# Start an app from a ⁠_server.yml⁠ file

You don't have to call `launch_server()` on a hosting platform that supports
`⁠_server.yml⁠`.

## Usage

``` r
launch_server(settings, host = NULL, port = NULL, ...)
```

## Arguments

|  |  |
|----|----|
| `settings` | String. The path to `⁠_server.yml⁠`. |
| `host`, `port` | The address and port to listen on. They replace the ones in
`⁠_server.yml⁠`, unless they are `NULL`. |
| `...` | Ignored. |

## Details

    engine: doorbell
    constructor: app.R
    options:
      host: 0.0.0.0
      port: 8000

`constructor` is an R file next to `⁠_server.yml⁠` that ends with a [`router()`](router.md)
or a call to [`serve()`](serve.md). Write its paths relative to that folder. `options` are
optional, and replace the arguments of [`serve()`](serve.md).

## Value

`NULL`, invisibly, after the server stops.
