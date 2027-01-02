# register_content_type() reports mistakes

    Code
      register_content_type(router(), "a/b")
    Condition
      Error in `register_content_type()`:
      ! Set `serialize`, `deserialize` or both.
    Code
      register_content_type(router(), "yaml", serialize = identity)
    Condition
      Error in `register_content_type()`:
      ! `content_type` must have types such as "application/yaml".
    Code
      register_content_type(router(), character(), serialize = identity)
    Condition
      Error in `register_content_type()`:
      ! `content_type` must have types such as "application/yaml".
    Code
      register_content_type(router(), "a/b", serialize = "x")
    Condition
      Error in `register_content_type()`:
      ! `serialize` must be a function or `NULL`, not the string "x".

# mistakes in the content type of a route are errors

    Code
      route_get(router(), "/", function() 1, content_type = 1)
    Condition
      Error in `route_get()`:
      ! `content_type` must be a single string or `NULL`, not the number 1.
    Code
      route_get(router(), "/", event_channel(), content_type = "text/csv")
    Condition
      Error in `route_get()`:
      ! `content_type` can't change the type of an `event_channel()`.

