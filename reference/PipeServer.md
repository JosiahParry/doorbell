# Pipe server

A server listening on a Unix domain socket or Windows named pipe. Create
with
[`startPipeServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md).

## Super class

[`Server`](https://josiahparry.github.io/doorbell/reference/Server.md)
-\> `PipeServer`

## Methods

### Public methods

- [`PipeServer$new()`](#method-PipeServer-initialize)

- [`PipeServer$getName()`](#method-PipeServer-getName)

- [`PipeServer$getMask()`](#method-PipeServer-getMask)

Inherited methods

- [`Server$getStaticPathOptions()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-getStaticPathOptions)
- [`Server$getStaticPaths()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-getStaticPaths)
- [`Server$isRunning()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-isRunning)
- [`Server$removeStaticPath()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-removeStaticPath)
- [`Server$setStaticPath()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-setStaticPath)
- [`Server$setStaticPathOption()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-setStaticPathOption)
- [`Server$stop()`](https://josiahparry.github.io/doorbell/reference/Server.html#method-stop)

------------------------------------------------------------------------

### `PipeServer$new()`

Start a server.

#### Usage

    PipeServer$new(name, mask, app, quiet = FALSE)

#### Arguments

- `name`:

  Path of the socket, or name of the named pipe.

- `mask`:

  Optional umask applied while creating the socket.

- `app`:

  An httpuv-style app; see
  [`startServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md).

- `quiet`:

  Ignored.

------------------------------------------------------------------------

### `PipeServer$getName()`

The socket path.

#### Usage

    PipeServer$getName()

------------------------------------------------------------------------

### `PipeServer$getMask()`

The umask used.

#### Usage

    PipeServer$getMask()
