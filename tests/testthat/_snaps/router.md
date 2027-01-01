# a wrong type in a path is an error

    Code
      route_get(router(), "/users/{active:lgl}", "x")
    Condition
      Error in `route_get()`:
      ! Unknown type "lgl" in "/users/{active:lgl}".
      i Use "int", "dbl", or "chr".
    Code
      route_websocket(router(), "/rooms/{id:}", function(ws) NULL)
    Condition
      Error in `route_websocket()`:
      ! Unknown type "" in "/rooms/{id:}".
      i Use "int", "dbl", or "chr".
    Code
      route_get(router(), "/files/{*path:int}", "x")
    Condition
      Error in `route_get()`:
      ! The rest of the path is always text, so it can't have a type in "/files/{*path:int}".
    Code
      route_get(router(), "/{id:int}/{id}", "x")
    Condition
      Error in `route_get()`:
      ! Path parameter "id" is used twice in "/{id:int}/{id}".
    Code
      serve(route_get(route_get(router(), "/a/{x:int}", "1"), "/a/{y}", "2"), port = 0,
      block = FALSE)
    Condition
      Error in `serve()`:
      ! Route `/a/{y}`: it matches the same requests as `/a/{x}`

# nest_router() joins paths and prints

    Code
      app
    Output
      <router>
        GET    /  # fixed response
        GET    /users
        GET    /users/{id}  # cached for 5s
        GET    /both
        POST   /both

# allow_cors() answers preflight requests

    Code
      allow_cors(router(), credentials = TRUE)
    Condition
      Error in `allow_cors()`:
      ! `credentials` needs explicit `origins`.

# a route that can't be added says why

    Code
      start(route_get(route_get(router(), "/a", "1"), "/a", "2"))
    Condition
      Error in `serve()`:
      ! Route `/a`: another route has the same method and path
    Code
      start(route_get(route_get(router(), "/a/{x}", "1"), "/a/{y}", "2"))
    Condition
      Error in `serve()`:
      ! Route `/a/{y}`: it matches the same requests as `/a/{x}`
    Code
      start(route_get(router(), "/a/{x", "1"))
    Condition
      Error in `serve()`:
      ! Route `/a/{x`: write a parameter as `{name}`
    Code
      start(route_get(router(), "/a/{*x}/b", "1"))
    Condition
      Error in `serve()`:
      ! Route `/a/{*x}/b`: `{*name}` must come last, after a `/`
    Code
      start(route_get(router(), "/{x}{y}", "1"))
    Condition
      Error in `serve()`:
      ! Route `/{x}{y}`: put a `/` between two parameters
    Code
      start(route(router(), "GE T", "/", "1"))
    Condition
      Error in `serve()`:
      ! Invalid method `GE T`
    Code
      route_static(router(), "/", "no-such-directory")
    Condition
      Error in `route_static()`:
      ! Can't find directory 'no-such-directory'.
      i The working directory is <wd>.

---

    Code
      . <- route_get(router(), "/users/<id>", "a")
    Condition
      Warning:
      The path "/users/<id>" matches only that exact text.
      i Write "{id}" for a parameter and "{*rest}" for the rest of the path.

# serve() says what to do about a port in use

    Code
      serve(router(), port = port, block = FALSE)
    Condition
      Error in `serve()`:
      ! Can't listen on "127.0.0.1", port <port>.
      x <reason>
      i This R session has a server there. Stop it with `doorbell::stopAllServers()`.

# a router prints its layers and settings

    Code
      app
    Output
      <router>
        GET      /a  # 1 layer
        PROPFIND /b
        *        any other path  # fallback
        + sessions
        + CORS for https://example.com
        + error handler
        + state: db

