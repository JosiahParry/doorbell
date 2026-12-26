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

