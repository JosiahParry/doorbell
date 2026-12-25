# serve() refuses routers that can't work

    Code
      add_context(router(), 1)
    Condition
      Error in `add_context()`:
      ! Name each value, as in `user = current_user`.
    Code
      add_context(router(), req = 1)
    Condition
      Error in `add_context()`:
      ! Rename `req`: doorbell uses that name.
    Code
      add_context(router(), size = length)
    Condition
      Error in `add_context()`:
      ! Wrap a primitive function in `\(...)`.
    Code
      start(route_get(add_context(router(), a = function(b) b, b = function(a) a),
      "/", function(a) a))
    Condition
      Error in `serve()`:
      ! Context values need each other: `a -> b -> a`.
    Code
      start(route_get(add_context(router(), a = function(b) b), "/", function(a) a))
    Condition
      Error in `serve()`:
      ! The context value `a` asks for `b`, which the router doesn't have.
      i It can name `req`, `params`, `query`, `body`, `context`, and `a`.
    Code
      start(route_get(on_request(router(), function(who) NULL), "/", "a"))
    Condition
      Error in `serve()`:
      ! An `on_request()` function for "/" asks for `who`, which the router doesn't have.
      i It can name `req`, `params`, `query`, `body`, and `context`.
    Code
      start(route_get(add_context(router(), id = 1), "/{id}", function(id) id))
    Condition
      Error in `serve()`:
      ! Rename the path parameter "id" in "/{id}": a context value has that name.
    Code
      start(route_get(add_context(router(), user = function(req) 1, name = function(
        user) user), "/", function(name) name, cache = 5))
    Condition
      Error in `serve()`:
      ! The cached route "/" can't use `name` and `user`.
      i The value can differ between visitors, and the cache sends one response to all of them.
    Code
      start(route_get(checked, "/a", function() "a", cache = 5))
    Condition
      Error in `serve()`:
      ! `on_request()` can't check "/a".
      i doorbell sends files and cached responses without calling R.
      i Put it in a separate router, beside the one with the hook.
    Code
      start(route_static(checked, "/files", tempdir()))
    Condition
      Error in `serve()`:
      ! `on_request()` can't check "/files".
      i doorbell sends files and cached responses without calling R.
      i Put it in a separate router, beside the one with the hook.
    Code
      nest_router(router(), "/x", route_static(checked, "/files", tempdir()))
    Condition
      Error in `nest_router()`:
      ! `on_request()` can't check "/files".
      i doorbell sends files and cached responses without calling R.
      i Put it in a separate router, beside the one with the hook.
    Code
      nest_router(router(), "/x", allow_cors(router()))
    Condition
      Error in `nest_router()`:
      ! Call `allow_cors()` on the outer router.

