# stream_request() checks its handler and route

    Code
      stream_request("a")
    Condition
      Error in `stream_request()`:
      ! `handler` must be a function, not the string "a".
    Code
      route_get(router(), "/", stream_request(function(stream) 1))
    Condition
      Error in `route_get()`:
      ! `stream_request()` can't handle "GET" or "HEAD", which have no body.
    Code
      route(router(), c("POST", "HEAD"), "/", stream_request(function(stream) 1))
    Condition
      Error in `route()`:
      ! `stream_request()` can't handle "GET" or "HEAD", which have no body.
    Code
      serve(route_post(router(), "/", stream_request(function(chunk) 1)), port = 0,
      block = FALSE)
    Condition
      Error in `serve()`:
      ! The handler for "/" asks for `chunk`, which doorbell doesn't pass.
      i It can name `stream`, `req`, and `state`.

