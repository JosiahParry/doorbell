# Stop and list servers

Use `stopServer()` to close a server and its connections, `stopAllServers()` to
close every server, and `listServers()` to list them.

## Usage

``` r
stopServer(server)

stopDaemonizedServer(server)

stopAllServers()

listServers()
```

## Arguments

|  |  |
|----|----|
| `server` | A server from [`startServer()`](startServer.md) or [`serve()`](serve.md). |

## Value

A list of running servers for `listServers()`, and `NULL`, invisibly, for
the others.

## Examples

``` r
server <- router() |> serve(port = 0, block = FALSE)
length(listServers())
stopServer(server)
stopAllServers()
```
