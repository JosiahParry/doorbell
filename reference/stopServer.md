# Stop and list servers

`stopServer()` closes a server and its connections. `stopAllServers()`
closes every server, and `listServers()` lists them.

## Usage

``` r
stopServer(server)

stopDaemonizedServer(server)

stopAllServers()

listServers()
```

## Arguments

- server:

  A server from
  [`startServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md)
  or
  [`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md).

## Value

`listServers()` returns a list of running servers. The others return
`NULL`, invisibly.

## Examples

``` r
server <- router() |> serve(port = 0, block = FALSE)
#> Serving on <http://127.0.0.1:38277>
length(listServers())
#> [1] 1
stopServer(server)
stopAllServers()
```
