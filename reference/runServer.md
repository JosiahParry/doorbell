# Run an 'httpuv' app until you interrupt R

Run an 'httpuv' app until you interrupt R

## Usage

``` r
runServer(host, port, app, interruptIntervalMs = NULL)
```

## Arguments

- host:

  String. Address to listen on, such as `"127.0.0.1"`.

- port:

  Integer. Port to listen on, or `0` for any free port.

- app:

  List or environment. The application.

- interruptIntervalMs:

  Not used.

## Value

`NULL`, invisibly, after
[`interrupt()`](https://josiahparry.github.io/doorbell/reference/service.md).

## Examples

``` r
if (interactive()) {
  runServer("127.0.0.1", 8080, list(
    call = function(req) list(status = 200L, headers = list(), body = "hi")
  ))
}
```
