# doorbell 0.1.0

First release.

* `router()`, `route()` and `serve()` build and run an app.
  Rust matches the routes, and handlers receive the arguments they name.

* `read_body()` decodes JSON, text, and forms with files.

* `respond()`, `respond_json()`, `respond_html()`, `respond_file()` and `redirect()` build responses.
  `set_header()` and `set_cookie()` change them, and `abort_request()` stops a handler.

* `route_static()` serves files, `route_websocket()` accepts WebSocket connections from the `origins` you allow, and the `cache` argument of `route_get()` keeps responses in memory.

* `on_request()`, `on_response()` and `on_error()` run code around handlers, `nest_router()` puts a router under a path, and `allow_cors()` answers preflight requests.

* `add_context()` names values that handlers can ask for, such as the signed-in user.
  `add_sessions()` stores data about a visitor in an encrypted cookie.

* `stream_response()` sends a body in chunks, `stream_events()` sends server-sent events, and `event_channel()` broadcasts events to many clients.

* `mask_shiny()`, `mask_plumber2()`, `mask_fiery()`, `mask_ambiorix()` and `mask_httpuv()` run apps built on httpuv.

* doorbell implements `startServer()` and the other functions in httpuv.
