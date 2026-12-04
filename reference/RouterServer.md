# Router server

A server running a
[`router()`](https://josiahparry.github.io/doorbell/reference/router.md).
Create with
[`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md).

## Super class

[`Server`](https://josiahparry.github.io/doorbell/reference/Server.md)
-\> `RouterServer`

## Methods

### Public methods

- [`RouterServer$new()`](#method-RouterServer-initialize)

- [`RouterServer$getHost()`](#method-RouterServer-getHost)

- [`RouterServer$getPort()`](#method-RouterServer-getPort)

Inherited methods

- [`Server$getStaticPathOptions()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-getStaticPathOptions)
- [`Server$getStaticPaths()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-getStaticPaths)
- [`Server$isRunning()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-isRunning)
- [`Server$removeStaticPath()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-removeStaticPath)
- [`Server$setStaticPath()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-setStaticPath)
- [`Server$setStaticPathOption()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-setStaticPathOption)
- [`Server$stop()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-stop)

------------------------------------------------------------------------

### `RouterServer$new()`

Start a server.

#### Usage

    RouterServer$new(router, host, port)

#### Arguments

- `router`:

  A
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md).

- `host, port`:

  Address to listen on.

------------------------------------------------------------------------

### `RouterServer$getHost()`

The host the server is bound to.

#### Usage

    RouterServer$getHost()

------------------------------------------------------------------------

### `RouterServer$getPort()`

The port the server is bound to.

#### Usage

    RouterServer$getPort()
