# sessions report mistakes

    Code
      add_sessions(router(), key = "short")
    Condition
      Error in `add_sessions()`:
      ! `key` must have at least 32 characters.
      i Make one with `create_session_key()`.
    Code
      route_get(router(), "/", set_session("a", a = 1))
    Condition
      Error in `route_get()`:
      ! Call `set_session()` and `clear_session()` in a function.
    Code
      set_session("a", 1)
    Condition
      Error in `set_session()`:
      ! Name each value, as in `user_id = 7`.
    Code
      nest_router(router(), "/x", add_sessions(router(), key = strrep("k", 32)))
    Condition
      Error in `nest_router()`:
      ! Call `add_sessions()` on the outer router.

