# an example must fit the type in the path

    Code
      local_app(add_openapi(route_get(router(), "/c/{id:int}", function(req) "c"),
      "Types"))
    Condition
      Error in `add_described_routes()`:
      ! The example in "@param id \"a1\"" above "GET /c/{id:int}" doesn't fit the path.
      i The type of "id" is "int".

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
      ! Unknown tag "@response" above "GET /a".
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
      ! Can't use "ok" in "@error" above "GET /c".
      i Write a status from 400 to 599, as in "@error 404".
    Code
      start(error_returned)
    Condition
      Error in `add_described_routes()`:
      ! Can't use "404" in "@returns" above "GET /f".
      i For a status from 400, use "@error".
    Code
      start(typed_query)
    Condition
      Error in `add_described_routes()`:
      ! Can't use a content type in "@query(\"text/csv\") n 1" above "GET /g".
      i Only "@body", "@returns" and "@error" have one.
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

