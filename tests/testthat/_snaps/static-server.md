# runStaticServer() prints informative console messages

    Code
      s <- runStaticServer(path_example_site(), background = TRUE, browse = FALSE)
    Message
      Serving: '/Users/user/path/to/site'
      View at: http://127.0.0.1:7446
    Code
      s$stop()

# route_static() says how long to keep a file

    Code
      route_static(router(), "/", ".", max_age = -1)
    Condition
      Error in `route_static()`:
      ! `max_age` must be a whole number larger than or equal to 0 or `NULL`, not the number -1.
    Code
      route_static(router(), "/", ".", max_age = "1 day")
    Condition
      Error in `route_static()`:
      ! `max_age` must be a whole number or `NULL`, not the string "1 day".

