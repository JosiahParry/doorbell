# Changelog

## doorbell 0.1.0

First release.

- [`router()`](https://josiahparry.github.io/doorbell/reference/router.md),
  [`route()`](https://josiahparry.github.io/doorbell/reference/route.md)
  and
  [`serve()`](https://josiahparry.github.io/doorbell/reference/serve.md)
  build and run an app. Rust matches the routes, and handlers receive
  the arguments they name.

- [`read_body()`](https://josiahparry.github.io/doorbell/reference/read_body.md)
  decodes JSON, text, and forms with files.

- `respond()`, `respond_json()`, `respond_html()`, `respond_file()` and
  [`redirect()`](https://josiahparry.github.io/doorbell/reference/response.md)
  build responses.
  [`set_header()`](https://josiahparry.github.io/doorbell/reference/set_header.md)
  and
  [`set_cookie()`](https://josiahparry.github.io/doorbell/reference/set_header.md)
  change them, and
  [`abort_request()`](https://josiahparry.github.io/doorbell/reference/abort_request.md)
  stops a handler.

- [`route_static()`](https://josiahparry.github.io/doorbell/reference/route_static.md)
  serves files,
  [`route_websocket()`](https://josiahparry.github.io/doorbell/reference/route_websocket.md)
  accepts WebSocket connections from the `origins` you allow, and the
  `cache` argument of
  [`route_get()`](https://josiahparry.github.io/doorbell/reference/route.md)
  keeps responses in memory.

- `on_request()`, `on_response()` and `on_error()` run code around
  handlers,
  [`nest_router()`](https://josiahparry.github.io/doorbell/reference/nest_router.md)
  puts a router under a path, and
  [`allow_cors()`](https://josiahparry.github.io/doorbell/reference/allow_cors.md)
  answers preflight requests.

- `add_context()` names values that handlers can ask for, such as the
  signed-in user.
  [`add_sessions()`](https://josiahparry.github.io/doorbell/reference/add_sessions.md)
  stores data about a visitor in an encrypted cookie.

- [`stream_response()`](https://josiahparry.github.io/doorbell/reference/stream_response.md)
  sends a body in chunks,
  [`stream_events()`](https://josiahparry.github.io/doorbell/reference/stream_events.md)
  sends server-sent events, and
  [`event_channel()`](https://josiahparry.github.io/doorbell/reference/event_channel.md)
  broadcasts events to many clients.

- [`mask_shiny()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md),
  [`mask_plumber2()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md),
  [`mask_fiery()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md),
  [`mask_ambiorix()`](https://josiahparry.github.io/doorbell/reference/mask_fiery.md)
  and
  [`mask_httpuv()`](https://josiahparry.github.io/doorbell/reference/mask_httpuv.md)
  run apps built on httpuv.

- doorbell implements
  [`startServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md)
  and the other functions in httpuv.
