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

