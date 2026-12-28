# mistakes in @tool are errors

    Code
      start(no_name)
    Condition
      Error in `add_described_routes()`:
      ! "@tool" above "GET /a" needs a name.
      i Use a named function as the handler, or write a name of letters, digits, "_", "-" and ".", as in "@tool list_cars".
    Code
      start(twice)
    Condition
      Error in `add_described_routes()`:
      ! Two routes have the tool name "f".
      i Write another name, as in "@tool f_2".
    Code
      start(same_argument)
    Condition
      Error in `add_described_routes()`:
      ! The tool "g" has more than one argument `id`.
    Code
      start(stream)
    Condition
      Error in `add_described_routes()`:
      ! The stream "GET /d" can't be a tool.
    Code
      nest_router(router(), "/a", add_mcp(router(), "A"))
    Condition
      Error in `nest_router()`:
      ! Call `add_mcp()` on the outer router.

