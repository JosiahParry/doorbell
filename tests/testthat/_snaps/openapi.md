# nest_router() groups routes and refuses add_openapi()

    Code
      nest_router(router(), "/a", add_openapi(router(), "A"))
    Condition
      Error in `nest_router()`:
      ! Call `add_openapi()` on the outer router.

# mistakes in docs are errors

    Code
      route_get(router(), "/", "a", docs = "text")
    Condition
      Error in `route_get()`:
      ! `docs` must be `describe_route()` or FALSE.
    Code
      describe_route(query = list(1))
    Condition
      Error in `describe_route()`:
      ! `query` must be a named list.
    Code
      describe_route(responses = list(ok = 1))
    Condition
      Error in `describe_route()`:
      ! Name each value in `responses` with a status, as in "200".

