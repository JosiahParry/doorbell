# handlers can't name unknown arguments

    Code
      start(route_get(router(), "/users/{id}", function(user) user))
    Condition
      Error in `serve()`:
      ! The handler for "/users/{id}" asks for `user`, which nothing provides.
      i It can name `req`, `params`, `query`, `body`, `provided`, and `id`.
    Code
      route_get(router(), "/{body}", function(body) body)
    Condition
      Error in `route_get()`:
      ! Rename path parameter "body": doorbell uses that name.
    Code
      start(route_websocket(router(), "/", function(ws, body) body))
    Condition
      Error in `serve()`:
      ! The handler for "/" asks for `body`, which nothing provides.
      i It can name `ws`, `req`, `params`, `query`, and `provided`.
    Code
      start(route_get(router(), "/", function(session) session$id))
    Condition
      Error in `serve()`:
      ! The handler for "/" asks for `session`, which nothing provides.
      i It can name `req`, `params`, `query`, `body`, and `provided`.
      i Call `add_sessions()` to use `session`.

