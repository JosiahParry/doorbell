# handlers can't name unknown arguments

    Code
      route_get(router(), "/users/{id}", function(user) user)
    Condition
      Error in `route_get()`:
      ! Handler argument `user` is not available for "/users/{id}".
      i Available arguments: `id`, `req`, `params`, `query`, and `body`.
    Code
      route_get(router(), "/{body}", function(body) body)
    Condition
      Error in `route_get()`:
      ! Rename path parameter "body": doorbell uses that name.
    Code
      route_websocket(router(), "/", function(ws, body) body)
    Condition
      Error in `route_websocket()`:
      ! Handler argument `body` is not available for "/".
      i Available arguments: `ws`, `req`, `params`, and `query`.

# a router refuses routes that skip its middleware

    Code
      start(route_get(guarded, "/a", function() "a", cache = 5))
    Condition
      Error in `serve()`:
      ! Middleware can't run for "/a".
      i Cached routes, files, event channels and WebSockets skip it.
      i Put it in a separate router and `mount()` it beside this one.
    Code
      start(route_static(guarded, "/files", tempdir()))
    Condition
      Error in `serve()`:
      ! Middleware can't run for "/files".
      i Cached routes, files, event channels and WebSockets skip it.
      i Put it in a separate router and `mount()` it beside this one.
    Code
      start(route_get(guarded, "/news", event_channel()))
    Condition
      Error in `serve()`:
      ! Middleware can't run for "/news".
      i Cached routes, files, event channels and WebSockets skip it.
      i Put it in a separate router and `mount()` it beside this one.
    Code
      start(route_websocket(guarded, "/ws", function(ws) NULL))
    Condition
      Error in `serve()`:
      ! Middleware can't run for "/ws".
      i Cached routes, files, event channels and WebSockets skip it.
      i Put it in a separate router and `mount()` it beside this one.
    Code
      mount(router(), "/x", route_get(guarded, "/a", function() "a", cache = 5))
    Condition
      Error in `mount()`:
      ! Middleware can't run for "/a".
      i Cached routes, files, event channels and WebSockets skip it.
      i Put it in a separate router and `mount()` it beside this one.
    Code
      start(mount(guarded, "/x", route_static(router(), "/files", tempdir())))
    Condition
      Error in `serve()`:
      ! Middleware can't run for "/x/files".
      i Cached routes, files, event channels and WebSockets skip it.
      i Put it in a separate router and `mount()` it beside this one.

