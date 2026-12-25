# cache must be a positive number for function handlers

    Code
      route_get(r, "/", function() "x", cache = 0)
    Condition
      Error in `route_get()`:
      ! `cache` must be positive.
    Code
      route_get(r, "/", function() "x", cache = "1")
    Condition
      Error in `route_get()`:
      ! `cache` must be a number, not the string "1".
    Code
      route_get(r, "/", "x", cache = 5)
    Condition
      Error in `route_get()`:
      ! `cache` needs a function handler.

