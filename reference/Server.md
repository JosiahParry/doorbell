# Server class

Parent class of
[WebServer](https://josiahparry.github.io/doorbell/reference/WebServer.md)
and
[PipeServer](https://josiahparry.github.io/doorbell/reference/PipeServer.md).

## Methods

### Public methods

- [`Server$stop()`](#method-Server-stop)

- [`Server$isRunning()`](#method-Server-isRunning)

- [`Server$getStaticPaths()`](#method-Server-getStaticPaths)

- [`Server$setStaticPath()`](#method-Server-setStaticPath)

- [`Server$removeStaticPath()`](#method-Server-removeStaticPath)

- [`Server$getStaticPathOptions()`](#method-Server-getStaticPathOptions)

- [`Server$setStaticPathOption()`](#method-Server-setStaticPathOption)

------------------------------------------------------------------------

### `Server$stop()`

Stop the server and close all its connections.

#### Usage

    Server$stop()

------------------------------------------------------------------------

### `Server$isRunning()`

Is the server running?

#### Usage

    Server$isRunning()

------------------------------------------------------------------------

### `Server$getStaticPaths()`

Static paths served directly from Rust.

#### Usage

    Server$getStaticPaths()

------------------------------------------------------------------------

### `Server$setStaticPath()`

Add or replace static paths.

#### Usage

    Server$setStaticPath(..., .list = NULL)

#### Arguments

- `...`:

  Named paths: a directory or a
  [`staticPath()`](https://josiahparry.github.io/doorbell/reference/staticPath.md).

- `.list`:

  A named list of the same.

------------------------------------------------------------------------

### `Server$removeStaticPath()`

Remove a static path.

#### Usage

    Server$removeStaticPath(path)

#### Arguments

- `path`:

  The URL path to remove.

------------------------------------------------------------------------

### `Server$getStaticPathOptions()`

Default options for static paths.

#### Usage

    Server$getStaticPathOptions()

------------------------------------------------------------------------

### `Server$setStaticPathOption()`

Change default options for static paths.

#### Usage

    Server$setStaticPathOption(..., .list = NULL)

#### Arguments

- `...`:

  Named options; see
  [`staticPathOptions()`](https://josiahparry.github.io/doorbell/reference/staticPathOptions.md).

- `.list`:

  A named list of the same.
