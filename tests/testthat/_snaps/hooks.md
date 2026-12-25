# serve() refuses routers that can't work

    Code
      provide(router(), 1)
    Condition
      Error in `provide()`:
      ! Name each value, as in `user = current_user`.
    Code
      provide(router(), req = 1)
    Condition
      Error in `provide()`:
      ! Rename `req`: doorbell uses that name.
    Code
      provide(router(), size = length)
    Condition
      Error in `provide()`:
      ! Wrap a primitive function in `\(...)`.
    Code
      start(route_get(provide(router(), a = function(b) b, b = function(a) a), "/",
      function(a) a))
    Condition
      Error in `serve()`:
      ! Provided values need each other: `a -> b -> a`.
    Code
      start(route_get(provide(router(), a = function(b) b), "/", function(a) a))
    Condition
      Error in `serve()`:
      ! The provided value `a` asks for `b`, which nothing provides.
      i It can name `req`, `params`, `query`, `body`, `provided`, and `a`.
    Code
      start(route_get(on_request(router(), function(who) NULL), "/", "a"))
    Condition
      Error in `serve()`:
      ! An `on_request()` function for "/" asks for `who`, which nothing provides.
      i It can name `req`, `params`, `query`, `body`, and `provided`.
    Code
      start(route_get(provide(router(), id = 1), "/{id}", function(id) id))
    Condition
      Error in `serve()`:
      ! Rename the path parameter "id" in "/{id}": a provided value has that name.
    Code
      start(route_get(provide(router(), user = function(req) 1, name = function(user)
        user), "/", function(name) name, cache = 5))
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

