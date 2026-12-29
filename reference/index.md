# Reference

## Build an app

- [router](router.md): Create a router
- [route](route.md): Add a route
- [route_static](route_static.md): Serve a directory of files
- [route_websocket](route_websocket.md): Accept WebSocket connections
- [route_fallback](route_fallback.md): Answer requests that match no route
- [add_layer](add_layer.md): Run a function before every route below
- [nest_router](nest_router.md): Put a router under a path
- [add_state](add_state.md): Share values with every handler
- [set_error_handler](set_error_handler.md): Answer when a handler fails
- [register_content_type](register_content_type.md): Read and write other formats
- [add_sessions](add_sessions.md): Remember a visitor
- [add_oidc](add_oidc.md): Sign people in with OpenID Connect
- [allow_cors](allow_cors.md): Allow requests from other sites
- [serve](serve.md): Start a server
- [launch_server](launch_server.md): Start the app that a ⁠_server.yml⁠ file describes

## Describe an API

- [add_openapi](add_openapi.md): Document an API
- [add_mcp](add_mcp.md): Offer routes as tools for language models

## Read requests

- [request](request.md): Requests
- [stream_request](stream_request.md): Read a request body in chunks

## Send responses

- [response](response.md): Build a response
- [set_header](set_header.md): Add headers and cookies
- [abort_request](abort_request.md): Stop with an error response
- [as_response](as_response.md): Convert a value to a response

## Stream

- [stream_response](stream_response.md): Stream a response
- [stream_events](stream_events.md): Stream server-sent events
- [event_channel](event_channel.md): Broadcast events to many clients
- [read_events](read_events.md): Read server-sent events

## Run other frameworks

- [mask_fiery](mask_fiery.md): Run a web framework on doorbell
- [mask_httpuv](mask_httpuv.md): Run a package that uses 'httpuv' on doorbell
- [api_cache](api_cache.md): Answer 'plumber2' routes from 'Rust'
- [send_stream](send_stream.md): Stream from another framework

## Functions from httpuv

- [startServer](startServer.md): Start an 'httpuv' app
- [stopServer](stopServer.md): Stop and list servers
- [runServer](runServer.md): Run an 'httpuv' app until you interrupt R
- [service](service.md): Process requests
- [WebSocket](WebSocket.md): WebSocket connections
- [staticPath](staticPath.md): Describe a directory of files to serve
- [staticPathOptions](staticPathOptions.md): Set default options for static paths
- [runStaticServer](runStaticServer.md): Serve a directory of files
- [randomPort](randomPort.md): Find a free port
- [encodeURI](encodeURI.md): Encode and decode URLs
- [rawToBase64](rawToBase64.md): Encode a raw vector as base64
- [ipFamily](ipFamily.md): Check whether an address is IPv4 or IPv6
- [getRNGState](getRNGState.md): Do nothing

## Options

- [doorbell-package](doorbell-package.md): doorbell: Fast HTTP and WebSocket Server Built in 'Rust'
