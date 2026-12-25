# cache accepts any positive time

    Code
      route(router(), c("GET", "POST"), "/", function() 1, cache = 60)
    Condition
      Error in `route()`:
      ! `cache` needs a "GET" route.

# doorbell checks arguments when you build the router

    Code
      route_error(router(), function(e) "a")
    Condition
      Error in `route_error()`:
      ! `handler` must accept 2 arguments: `error` and `req`.
    Code
      add_middleware(router(), function() "a")
    Condition
      Error in `add_middleware()`:
      ! `middleware` must accept 2 arguments: `req` and `forward`.
    Code
      allow_cors(router(), "https://example.com/")
    Condition
      Error in `allow_cors()`:
      ! `origins` can't contain "https://example.com/".
      i Write a scheme and host, such as "https://example.com".
    Code
      route_websocket(router(), "/", function(ws) NULL, origins = "example.com")
    Condition
      Error in `route_websocket()`:
      ! `origins` can't contain "example.com".
      i Write a scheme and host, such as "https://example.com".
    Code
      serve(allow_cors(route(router(), "OPTIONS", "/", "a")), port = 0)
    Condition
      Error in `serve()`:
      ! `allow_cors()` answers every "OPTIONS" request, so a route can't.
    Code
      set_cookie("a", "__Host-id", "1")
    Condition
      Error in `set_cookie()`:
      ! A cookie named "__Host-id" needs `secure = TRUE`.

---

    Code
      . <- route_get(router(), "/users/:id", "a")
    Condition
      Warning:
      The path "/users/:id" matches only that exact text.
      i Write "{id}" for a parameter and "{*rest}" for the rest of the path.
    Code
      . <- route_get(router(), "/files/*", "a")
    Condition
      Warning:
      The path "/files/*" matches only that exact text.
      i Write "{id}" for a parameter and "{*rest}" for the rest of the path.

