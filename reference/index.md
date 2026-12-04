# Package index

## Build an app

Routes are matched in Rust; R only runs the handlers that need it.

- [`router()`](https://josiahparry.github.io/doorbell/reference/router.md)
  [`route()`](https://josiahparry.github.io/doorbell/reference/router.md)
  [`route_static()`](https://josiahparry.github.io/doorbell/reference/router.md)
  [`route_fallback()`](https://josiahparry.github.io/doorbell/reference/router.md)
  : Route requests to R functions
- [`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md)
  : Serve a router
- [`http_response()`](https://josiahparry.github.io/doorbell/reference/http_response.md)
  [`fixed_response()`](https://josiahparry.github.io/doorbell/reference/http_response.md)
  : Responses
- [`HttpRequest`](https://josiahparry.github.io/doorbell/reference/HttpRequest.md)
  : An HTTP request as seen from R.
- [`RouterServer`](https://josiahparry.github.io/doorbell/reference/RouterServer.md)
  : Router server

## Streaming

Send a response in chunks, or events over a long-lived connection.

- [`sse()`](https://josiahparry.github.io/doorbell/reference/sse.md) :
  Server-sent events
- [`sse_channel()`](https://josiahparry.github.io/doorbell/reference/sse_channel.md)
  : Broadcast event streams
- [`sse_upgrade()`](https://josiahparry.github.io/doorbell/reference/sse_upgrade.md)
  [`sse_handler()`](https://josiahparry.github.io/doorbell/reference/sse_upgrade.md)
  : Server-sent events in existing frameworks
- [`SseStream`](https://josiahparry.github.io/doorbell/reference/SseStream.md)
  : One client's event stream, as seen from R.
- [`SseChannel`](https://josiahparry.github.io/doorbell/reference/SseChannel.md)
  : An event stream many clients subscribe to. Publishing formats the
  event once; Rust copies it to every subscriber.
- [`stream_response()`](https://josiahparry.github.io/doorbell/reference/stream_response.md)
  [`stream_upgrade()`](https://josiahparry.github.io/doorbell/reference/stream_response.md)
  : Streamed responses
- [`ResponseStream`](https://josiahparry.github.io/doorbell/reference/ResponseStream.md)
  : One client's streamed response, as seen from R.

## Existing frameworks

Run apps built on httpuv on doorbell, and serve some of their routes
from Rust.

- [`mask_fiery()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
  [`mask_plumber2()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
  [`mask_shiny()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
  [`mask_ambiorix()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
  : Run a web framework on doorbell
- [`mask_httpuv()`](https://josiahparry.github.io/doorbell/reference/mask_httpuv.md)
  [`unmask_httpuv()`](https://josiahparry.github.io/doorbell/reference/mask_httpuv.md)
  : Run a package that imports httpuv on doorbell
- [`api_cache()`](https://josiahparry.github.io/doorbell/reference/api_cache.md)
  [`api_fixed()`](https://josiahparry.github.io/doorbell/reference/api_cache.md)
  [`api_channel()`](https://josiahparry.github.io/doorbell/reference/api_cache.md)
  : Serve plumber2 routes from Rust

## httpuv-compatible API

The functions and classes httpuv provides, implemented on doorbell.

- [`startServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md)
  [`startPipeServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md)
  [`startDaemonizedServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md)
  : Create an HTTP/WebSocket server
- [`stopServer()`](https://josiahparry.github.io/doorbell/reference/stopServer.md)
  [`stopDaemonizedServer()`](https://josiahparry.github.io/doorbell/reference/stopServer.md)
  [`stopAllServers()`](https://josiahparry.github.io/doorbell/reference/stopServer.md)
  [`listServers()`](https://josiahparry.github.io/doorbell/reference/stopServer.md)
  : Stop servers
- [`runServer()`](https://josiahparry.github.io/doorbell/reference/runServer.md)
  : Run a server until interrupted
- [`service()`](https://josiahparry.github.io/doorbell/reference/service.md)
  : Process requests
- [`interrupt()`](https://josiahparry.github.io/doorbell/reference/interrupt.md)
  : Interrupt the service loop
- [`WebSocket`](https://josiahparry.github.io/doorbell/reference/WebSocket.md)
  : WebSocket connection
- [`staticPath()`](https://josiahparry.github.io/doorbell/reference/staticPath.md)
  [`excludeStaticPath()`](https://josiahparry.github.io/doorbell/reference/staticPath.md)
  : Serve files from a directory
- [`staticPathOptions()`](https://josiahparry.github.io/doorbell/reference/staticPathOptions.md)
  : Options for static paths
- [`runStaticServer()`](https://josiahparry.github.io/doorbell/reference/runStaticServer.md)
  : Serve a directory
- [`randomPort()`](https://josiahparry.github.io/doorbell/reference/randomPort.md)
  : Find a free TCP port
- [`decodeURI()`](https://josiahparry.github.io/doorbell/reference/encodeURI.md)
  [`decodeURIComponent()`](https://josiahparry.github.io/doorbell/reference/encodeURI.md)
  [`encodeURI()`](https://josiahparry.github.io/doorbell/reference/encodeURI.md)
  [`encodeURIComponent()`](https://josiahparry.github.io/doorbell/reference/encodeURI.md)
  : URI encoding and decoding
- [`rawToBase64()`](https://josiahparry.github.io/doorbell/reference/rawToBase64.md)
  : Convert a raw vector to a base64 string
- [`ipFamily()`](https://josiahparry.github.io/doorbell/reference/ipFamily.md)
  : Is an address IPv4 or IPv6?

## Internals

- [`doorbell`](https://josiahparry.github.io/doorbell/reference/doorbell-package.md)
  [`doorbell-package`](https://josiahparry.github.io/doorbell/reference/doorbell-package.md)
  : doorbell: Fast HTTP and WebSocket Server Built in Rust

- [`Server`](https://josiahparry.github.io/doorbell/reference/Server.md)
  : Server class

- [`WebServer`](https://josiahparry.github.io/doorbell/reference/WebServer.md)
  : Web server

- [`PipeServer`](https://josiahparry.github.io/doorbell/reference/PipeServer.md)
  : Pipe server

- [`HttpServer`](https://josiahparry.github.io/doorbell/reference/HttpServer.md)
  :

  A running server. Dropping it does not stop it; call
  [`stop()`](https://rdrr.io/r/base/stop.html).

- [`HttpRouter`](https://josiahparry.github.io/doorbell/reference/HttpRouter.md)
  : A set of routes, built from R and handed to a server when it starts.

- [`WsHandle`](https://josiahparry.github.io/doorbell/reference/WsHandle.md)
  : R's handle to a WebSocket connection.

- [`as.staticPath()`](https://josiahparry.github.io/doorbell/reference/as.staticPath.md)
  : Convert to a staticPath

- [`getRNGState()`](https://josiahparry.github.io/doorbell/reference/getRNGState.md)
  : Compatibility no-op
