# Stop and list servers

`stopServer()` closes a server and its connections. `stopAllServers()` closes
every server, and `listServers()` lists them.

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

`listServers()` returns a list of running servers. The others return
`NULL`, invisibly.

## Examples

``` r
server <- router() |> serve(port = 0, block = FALSE)
length(listServers())
stopServer(server)
stopAllServers()
```
