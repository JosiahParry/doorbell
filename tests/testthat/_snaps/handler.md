# handlers can't name unknown arguments

    Code
      start(route_get(router(), "/users/{id}", function(user) user))
    Condition
      Error in `serve()`:
      ! The handler for "/users/{id}" asks for `user`, which doorbell doesn't pass.
      i It can name `req` and `state`.
    Code
      start(route_get(router(), "/users/{id}", function(id) id))
    Condition
      Error in `serve()`:
      ! The handler for "/users/{id}" asks for `id`, which doorbell doesn't pass.
      i It can name `req` and `state`.
      i Use `req$params$id`.
    Code
      start(route_websocket(router(), "/", function(ws, body) body))
    Condition
      Error in `serve()`:
      ! The handler for "/" asks for `body`, which doorbell doesn't pass.
      i It can name `ws`, `req`, and `state`.
      i Use `req$body`.
    Code
      start(route_get(add_state(router(), db = 1), "/", function(db) db))
    Condition
      Error in `serve()`:
      ! The handler for "/" asks for `db`, which doorbell doesn't pass.
      i It can name `req` and `state`.
      i Use `state$db`.
    Code
      start(route_get(router(), "/", function() 1, layers = list(function(who) who)))
    Condition
      Error in `serve()`:
      ! Layer 1 of "/" asks for `who`, which doorbell doesn't pass.
      i It can name `req` and `state`.
    Code
      start(route_get(router(), "/", function(error) 1))
    Condition
      Error in `serve()`:
      ! The handler for "/" asks for `error`, which doorbell doesn't pass.
      i It can name `req` and `state`.

