# routers refuse what can't work

    Code
      add_state(router(), 1)
    Condition
      Error in `add_state()`:
      ! Name each value, as in `db = connection`.
    Code
      route_get(router(), "/", "a", layers = function() 1)
    Condition
      Error in `route_get()`:
      ! `layers` must be a list of functions.
    Code
      route_get(router(), "/", "a", layers = list("b"))
    Condition
      Error in `route_get()`:
      ! `layers` must be a list of functions.
    Code
      route_get(router(), "/", function() "a", layers = list(function() 1), cache = 5)
    Condition
      Error in `route_get()`:
      ! A route can't have both `layers` and `cache`.
      i doorbell sends a cached response without calling R.
    Code
      route_get(router(), "/a/{id}/b/{id}", function() 1)
    Condition
      Error in `route_get()`:
      ! Path parameter "id" is used twice in "/a/{id}/b/{id}".
    Code
      nest_router(router(), "/a/{id}", route_get(router(), "/{id}", function() 1))
    Condition
      Error in `nest_router()`:
      ! Path parameter "id" is used twice in "/a/{id}/{id}".
    Code
      nest_router(router(), "/x", allow_cors(router()))
    Condition
      Error in `nest_router()`:
      ! Call `allow_cors()` on the outer router.
    Code
      set_error_handler(router(), "a")
    Condition
      Error in `set_error_handler()`:
      ! `handler` must be a function, not the string "a".
    Code
      serve(set_error_handler(route_get(router(), "/", function() 1), function(what)
      1), port = 0, block = FALSE)
    Condition
      Error in `serve()`:
      ! The error handler for "/" asks for `what`, which doorbell doesn't pass.
      i It can name `error`, `req`, and `state`.

# add_layer() refuses what R never sees

    Code
      route_static(app, "/files", ".")
    Condition
      Error in `route_static()`:
      ! Layers can't protect the files at "/files".
      i doorbell sends files without calling R.
      i Write `route_static()` above `add_layer()`.
    Code
      route_get(app, "/cached", function() "a", cache = 60)
    Condition
      Error in `route_get()`:
      ! A route can't have both `layers` and `cache`.
      i doorbell sends a cached response without calling R.
      i Write the route above `add_layer()`.
    Code
      nest_router(app, "/inner", cached)
    Condition
      Error in `nest_router()`:
      ! Layers can't protect "/cached".
      i doorbell sends cached responses and files without calling R.
    Code
      add_layer(app, "text")
    Condition
      Error in `add_layer()`:
      ! `layer` must be a function, not the string "text".

