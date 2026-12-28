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
      ! `docs` must be `TRUE` or `FALSE`, not the string "text".

---

    Code
      start(wrong_tag)
    Condition
      Error in `add_described_routes()`:
      ! Unknown tag "@returns" above "GET /a".
    Code
      start(wrong_param)
    Condition
      Error in `add_described_routes()`:
      ! Can't use "n" in "@param" above "GET /b".
      i Name a parameter in the path. For the query string, use "@query".
    Code
      start(wrong_status)
    Condition
      Error in `add_described_routes()`:
      ! Can't use "ok" in "@response" above "GET /c".
      i Write a status, as in "@response 200".
    Code
      start(wrong_code)
    Condition
      Error in `add_described_routes()`:
      ! Can't read "@query n 1 2" above "GET /d".
      i Write one R value. Put text after `#`.
    Code
      start(fails)
    Condition
      Error in `add_described_routes()`:
      ! Can't run "@query n no_such_object" above "GET /e".
      Caused by error:
      ! object 'no_such_object' not found

