# Server classes

Create a `WebServer` with [`startServer()`](startServer.md), and a `PipeServer` with
[`startPipeServer()`](startServer.md). Both inherit from `Server`.

## Value

A server object.

## Methods

#### Public methods

- [`Server$stop()`](#method-Server-stop)

- [`Server$isRunning()`](#method-Server-isRunning)

- [`Server$getStaticPaths()`](#method-Server-getStaticPaths)

- [`Server$setStaticPath()`](#method-Server-setStaticPath)

- [`Server$removeStaticPath()`](#method-Server-removeStaticPath)

- [`Server$getStaticPathOptions()`](#method-Server-getStaticPathOptions)

- [`Server$setStaticPathOption()`](#method-Server-setStaticPathOption)

------------------------------------------------------------------------

#### `Server$stop()`

Stop the server and close all its connections.

##### Usage

    Server$stop()

------------------------------------------------------------------------

#### `Server$isRunning()`

Check whether the server is running.

##### Usage

    Server$isRunning()

------------------------------------------------------------------------

#### `Server$getStaticPaths()`

List the static paths.

##### Usage

    Server$getStaticPaths()

------------------------------------------------------------------------

#### `Server$setStaticPath()`

Add or replace static paths.

##### Usage

    Server$setStaticPath(..., .list = NULL)

##### Arguments

`...`  
Named paths: a directory or a [`staticPath()`](staticPath.md).

`.list`  
A named list of the same.

------------------------------------------------------------------------

#### `Server$removeStaticPath()`

Remove a static path.

##### Usage

    Server$removeStaticPath(path)

##### Arguments

`path`  
The URL path to remove.

------------------------------------------------------------------------

#### `Server$getStaticPathOptions()`

Get the default options for static paths.

##### Usage

    Server$getStaticPathOptions()

------------------------------------------------------------------------

#### `Server$setStaticPathOption()`

Change default options for static paths.

##### Usage

    Server$setStaticPathOption(..., .list = NULL)

##### Arguments

`...`  
Named options. See [`staticPathOptions()`](staticPathOptions.md).

`.list`  
A named list of the same.

## Super class

[`Server`](Server.md) -\> `WebServer`

## Methods

#### Public methods

- [`WebServer$new()`](#method-WebServer-initialize)

- [`WebServer$getHost()`](#method-WebServer-getHost)

- [`WebServer$getPort()`](#method-WebServer-getPort)

Inherited methods

- [`Server$getStaticPathOptions()`](Server.md#method-Server-getStaticPathOptions)
- [`Server$getStaticPaths()`](Server.md#method-Server-getStaticPaths)
- [`Server$isRunning()`](Server.md#method-Server-isRunning)
- [`Server$removeStaticPath()`](Server.md#method-Server-removeStaticPath)
- [`Server$setStaticPath()`](Server.md#method-Server-setStaticPath)
- [`Server$setStaticPathOption()`](Server.md#method-Server-setStaticPathOption)
- [`Server$stop()`](Server.md#method-Server-stop)

------------------------------------------------------------------------

#### `WebServer$new()`

Start a server.

##### Usage

    WebServer$new(host, port, app, quiet = FALSE)

##### Arguments

`host, port`  
Address to listen on.

`app`  
An app. See [`startServer()`](startServer.md).

`quiet`  
Not used.

------------------------------------------------------------------------

#### `WebServer$getHost()`

Get the address.

##### Usage

    WebServer$getHost()

------------------------------------------------------------------------

#### `WebServer$getPort()`

Get the port.

##### Usage

    WebServer$getPort()

## Super class

[`Server`](Server.md) -\> `PipeServer`

## Methods

#### Public methods

- [`PipeServer$new()`](#method-PipeServer-initialize)

- [`PipeServer$getName()`](#method-PipeServer-getName)

- [`PipeServer$getMask()`](#method-PipeServer-getMask)

Inherited methods

- [`Server$getStaticPathOptions()`](Server.md#method-Server-getStaticPathOptions)
- [`Server$getStaticPaths()`](Server.md#method-Server-getStaticPaths)
- [`Server$isRunning()`](Server.md#method-Server-isRunning)
- [`Server$removeStaticPath()`](Server.md#method-Server-removeStaticPath)
- [`Server$setStaticPath()`](Server.md#method-Server-setStaticPath)
- [`Server$setStaticPathOption()`](Server.md#method-Server-setStaticPathOption)
- [`Server$stop()`](Server.md#method-Server-stop)

------------------------------------------------------------------------

#### `PipeServer$new()`

Start a server.

##### Usage

    PipeServer$new(name, mask, app, quiet = FALSE)

##### Arguments

`name`  
Path of the socket, or name of the named pipe.

`mask`  
The umask for creating the socket, or `NULL`.

`app`  
An app. See [`startServer()`](startServer.md).

`quiet`  
Not used.

------------------------------------------------------------------------

#### `PipeServer$getName()`

Get the socket path.

##### Usage

    PipeServer$getName()

------------------------------------------------------------------------

#### `PipeServer$getMask()`

Get the umask.

##### Usage

    PipeServer$getMask()
