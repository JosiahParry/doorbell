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

# an object that JSON can't hold gets a clear error

    Code
      write_json(list(a = 1, b = quote(x + y)))
    Condition
      Error:
      ! Can't write a list as JSON.
      x It contains a call.
      i Return text, a data frame or a list of plain values.
    Code
      write_json(structure(list(mean), class = "model"))
    Condition
      Error:
      ! Can't write a <model> object as JSON.
      x It contains a function.
      i Return text, a data frame or a list of plain values.
    Code
      write_json(0+1i)
    Condition
      Error:
      ! Can't write a complex number as JSON.
      i Return text, a data frame or a list of plain values.
    Code
      write_json(list(new.env()))
    Condition
      Error:
      ! Can't write a list as JSON.
      x It contains an environment.
      i Return text, a data frame or a list of plain values.

# the log says where an error happened

    Code
      . <- ask(s, "/users/7")
    Message
      doorbell: error in GET /users/{id}, `find_user()`: No user 7
    Code
      . <- ask(s, "/", "POST")
    Message
      doorbell: error in POST /: Out of tea
    Code
      . <- ask(s, "/nope")
    Message
      doorbell: error in the fallback: Lost

