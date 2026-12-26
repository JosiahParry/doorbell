# Package index

## Build an app

- [`router()`](https://josiahparry.github.io/doorbell/reference/router.md)
  : Create a router

- [`route()`](https://josiahparry.github.io/doorbell/reference/route.md)
  [`route_get()`](https://josiahparry.github.io/doorbell/reference/route.md)
  [`route_post()`](https://josiahparry.github.io/doorbell/reference/route.md)
  [`route_put()`](https://josiahparry.github.io/doorbell/reference/route.md)
  [`route_patch()`](https://josiahparry.github.io/doorbell/reference/route.md)
  [`route_delete()`](https://josiahparry.github.io/doorbell/reference/route.md)
  : Add a route

- [`route_static()`](https://josiahparry.github.io/doorbell/reference/route_static.md)
  : Serve a directory of files

- [`route_websocket()`](https://josiahparry.github.io/doorbell/reference/route_websocket.md)
  : Accept WebSocket connections

- [`route_fallback()`](https://josiahparry.github.io/doorbell/reference/route_fallback.md)
  : Answer requests that match no route

- [`nest_router()`](https://josiahparry.github.io/doorbell/reference/nest_router.md)
  : Put a router under a path

- [`add_state()`](https://josiahparry.github.io/doorbell/reference/add_state.md)
  : Share values with every handler

- [`set_error_handler()`](https://josiahparry.github.io/doorbell/reference/set_error_handler.md)
  : Answer when a handler fails

- [`register_content_type()`](https://josiahparry.github.io/doorbell/reference/register_content_type.md)
  : Read and write other formats

- [`add_sessions()`](https://josiahparry.github.io/doorbell/reference/add_sessions.md)
  [`create_session_key()`](https://josiahparry.github.io/doorbell/reference/add_sessions.md)
  [`set_session()`](https://josiahparry.github.io/doorbell/reference/add_sessions.md)
  [`clear_session()`](https://josiahparry.github.io/doorbell/reference/add_sessions.md)
  : Remember a visitor

- [`add_oidc()`](https://josiahparry.github.io/doorbell/reference/add_oidc.md)
  : Sign people in with OpenID Connect

- [`allow_cors()`](https://josiahparry.github.io/doorbell/reference/allow_cors.md)
  : Allow requests from other sites

- [`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md)
  : Start a server

- [`launch_server()`](https://josiahparry.github.io/doorbell/reference/launch_server.md)
  :

  Start the app that a `_server.yml` file describes

## Document an API

- [`add_openapi()`](https://josiahparry.github.io/doorbell/reference/add_openapi.md)
  : Document an API
- [`describe_route()`](https://josiahparry.github.io/doorbell/reference/describe_route.md)
  : Describe a route

## Read requests

- [`request`](https://josiahparry.github.io/doorbell/reference/request.md)
  : Requests
- [`read_body()`](https://josiahparry.github.io/doorbell/reference/read_body.md)
  : Decode a request body

## Send responses

- [`response()`](https://josiahparry.github.io/doorbell/reference/response.md)
  [`response_file()`](https://josiahparry.github.io/doorbell/reference/response.md)
  [`redirect()`](https://josiahparry.github.io/doorbell/reference/response.md)
  : Build a response
- [`set_header()`](https://josiahparry.github.io/doorbell/reference/set_header.md)
  [`set_cookie()`](https://josiahparry.github.io/doorbell/reference/set_header.md)
  [`delete_cookie()`](https://josiahparry.github.io/doorbell/reference/set_header.md)
  : Add headers and cookies
- [`abort_request()`](https://josiahparry.github.io/doorbell/reference/abort_request.md)
  : Stop with an error response
- [`as_response()`](https://josiahparry.github.io/doorbell/reference/as_response.md)
  : Convert a value to a response

## Stream

- [`stream_response()`](https://josiahparry.github.io/doorbell/reference/stream_response.md)
  : Stream a response
- [`stream_events()`](https://josiahparry.github.io/doorbell/reference/stream_events.md)
  : Stream server-sent events
- [`event_channel()`](https://josiahparry.github.io/doorbell/reference/event_channel.md)
  : Broadcast events to many clients

## Run other frameworks

- [`mask_fiery()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
  [`mask_plumber2()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
  [`mask_shiny()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
  [`mask_ambiorix()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
  : Run a web framework on doorbell
- [`mask_httpuv()`](https://josiahparry.github.io/doorbell/reference/mask_httpuv.md)
  [`unmask_httpuv()`](https://josiahparry.github.io/doorbell/reference/mask_httpuv.md)
  : Run a package that uses 'httpuv' on doorbell
- [`api_cache()`](https://josiahparry.github.io/doorbell/reference/api_cache.md)
  [`api_respond()`](https://josiahparry.github.io/doorbell/reference/api_cache.md)
  [`api_channel()`](https://josiahparry.github.io/doorbell/reference/api_cache.md)
  : Answer 'plumber2' routes from 'Rust'
- [`send_stream()`](https://josiahparry.github.io/doorbell/reference/send_stream.md)
  [`handle_events()`](https://josiahparry.github.io/doorbell/reference/send_stream.md)
  : Stream from another framework

## Functions from httpuv

These work as they do in httpuv.

- [`startServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md)
  [`startPipeServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md)
  [`startDaemonizedServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md)
  : Start an 'httpuv' app
- [`stopServer()`](https://josiahparry.github.io/doorbell/reference/stopServer.md)
  [`stopDaemonizedServer()`](https://josiahparry.github.io/doorbell/reference/stopServer.md)
  [`stopAllServers()`](https://josiahparry.github.io/doorbell/reference/stopServer.md)
  [`listServers()`](https://josiahparry.github.io/doorbell/reference/stopServer.md)
  : Stop and list servers
- [`runServer()`](https://josiahparry.github.io/doorbell/reference/runServer.md)
  : Run an 'httpuv' app until you interrupt R
- [`service()`](https://josiahparry.github.io/doorbell/reference/service.md)
  [`interrupt()`](https://josiahparry.github.io/doorbell/reference/service.md)
  : Process requests
- [`WebSocket`](https://josiahparry.github.io/doorbell/reference/WebSocket.md)
  : WebSocket connections
- [`staticPath()`](https://josiahparry.github.io/doorbell/reference/staticPath.md)
  [`excludeStaticPath()`](https://josiahparry.github.io/doorbell/reference/staticPath.md)
  : Describe a directory of files to serve
- [`staticPathOptions()`](https://josiahparry.github.io/doorbell/reference/staticPathOptions.md)
  : Set default options for static paths
- [`runStaticServer()`](https://josiahparry.github.io/doorbell/reference/runStaticServer.md)
  : Serve a directory of files
- [`randomPort()`](https://josiahparry.github.io/doorbell/reference/randomPort.md)
  : Find a free port
- [`encodeURI()`](https://josiahparry.github.io/doorbell/reference/encodeURI.md)
  [`encodeURIComponent()`](https://josiahparry.github.io/doorbell/reference/encodeURI.md)
  [`decodeURI()`](https://josiahparry.github.io/doorbell/reference/encodeURI.md)
  [`decodeURIComponent()`](https://josiahparry.github.io/doorbell/reference/encodeURI.md)
  : Encode and decode URLs
- [`rawToBase64()`](https://josiahparry.github.io/doorbell/reference/rawToBase64.md)
  : Encode a raw vector as base64
- [`ipFamily()`](https://josiahparry.github.io/doorbell/reference/ipFamily.md)
  : Check whether an address is IPv4 or IPv6
- [`getRNGState()`](https://josiahparry.github.io/doorbell/reference/getRNGState.md)
  : Do nothing

## Options

- [`doorbell`](https://josiahparry.github.io/doorbell/reference/doorbell-package.md)
  [`doorbell-package`](https://josiahparry.github.io/doorbell/reference/doorbell-package.md)
  : doorbell: Fast HTTP and WebSocket Server Built in 'Rust'
