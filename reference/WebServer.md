# Web server

A server listening on a TCP port. Create with
[`startServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md).

## Super class

[`Server`](https://josiahparry.github.io/doorbell/reference/Server.md)
-\> `WebServer`

## Methods

### Public methods

- [`WebServer$new()`](#method-WebServer-initialize)

- [`WebServer$getHost()`](#method-WebServer-getHost)

- [`WebServer$getPort()`](#method-WebServer-getPort)

Inherited methods

- [`Server$getStaticPathOptions()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-getStaticPathOptions)
- [`Server$getStaticPaths()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-getStaticPaths)
- [`Server$isRunning()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-isRunning)
- [`Server$removeStaticPath()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-removeStaticPath)
- [`Server$setStaticPath()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-setStaticPath)
- [`Server$setStaticPathOption()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-setStaticPathOption)
- [`Server$stop()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-stop)

------------------------------------------------------------------------

### `WebServer$new()`

Start a server.

#### Usage

    WebServer$new(host, port, app, quiet = FALSE)

#### Arguments

- `host, port`:

  Address to listen on.

- `app`:

  An httpuv-style app; see
  [`startServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md).

- `quiet`:

  Ignored; errors are always raised.

------------------------------------------------------------------------

### `WebServer$getHost()`

The host the server is bound to.

#### Usage

    WebServer$getHost()

------------------------------------------------------------------------

### `WebServer$getPort()`

The port the server is bound to.

#### Usage

    WebServer$getPort()
