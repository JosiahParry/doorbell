# response() chooses the content type for its body

    Code
      response("hi", 201L)
    Output
      <response 201>
        Content-Type: text/plain; charset=UTF-8
      
      hi
    Code
      response(as.raw(1))
    Output
      <response 200>
        Content-Type: application/octet-stream
      
      
    Code
      response()
    Output
      <response 200>
    Code
      response(list(a = 1, b = c("x", "y")))
    Output
      <response 200>
        Content-Type: application/json
      
      {"a":1.0,"b":["x","y"]}
    Code
      response(I("a"))
    Output
      <response 200>
        Content-Type: application/json
      
      ["a"]
    Code
      response("a,b", headers = list(`content-type` = "text/csv"))
    Output
      <response 200>
        content-type: text/csv
      
      a,b
    Code
      response("<p>", content_type = "text/html")
    Output
      <response 200>
        Content-Type: text/html; charset=UTF-8
      
      <p>
    Code
      response("{}", content_type = "application/json")
    Output
      <response 200>
        Content-Type: application/json
      
      {}
    Code
      response(mtcars, content_type = "application/yaml")
    Output
      <response 200>
        Content-Type: application/yaml
      
      a <data.frame> object
    Code
      redirect("/next", 303L)
    Output
      <response 303>
        Location: /next

# response() and friends validate their input

    Code
      response(mean)
    Condition
      Error:
      ! Can't convert a function to a response.
      i Return text, a data frame or a list, or set `content_type` in `response()`.
    Code
      response(response("a"))
    Condition
      Error in `response()`:
      ! `body` can't be a <doorbell_response> object.
    Code
      response(promises::promise_resolve(1))
    Condition
      Error in `response()`:
      ! `body` can't be a <promise> object.
    Code
      response("x", 42L)
    Condition
      Error in `response()`:
      ! `status` must be a whole number between 200 and 599, not the number 42.
    Code
      response("x", headers = list("no name"))
    Condition
      Error in `response()`:
      ! `headers` must have names.
    Code
      response("x", content_type = 1)
    Condition
      Error in `response()`:
      ! `content_type` must be a single string, not the number 1.
    Code
      response_file("no-such-file")
    Condition
      Error in `response_file()`:
      ! Can't find file 'no-such-file'.
    Code
      redirect("/", 200L)
    Condition
      Error in `redirect()`:
      ! `status` must be a whole number between 300 and 399, not the number 200.
    Code
      abort_request(200L)
    Condition
      Error in `abort_request()`:
      ! `status` must be a whole number between 400 and 599, not the number 200.
    Code
      set_cookie("x", "bad name", "1")
    Condition
      Error in `set_cookie()`:
      ! "bad name" is not a valid cookie name.
    Code
      set_cookie("x", "a", "1", path = "/; Secure")
    Condition
      Error in `set_cookie()`:
      ! `path` and `domain` can't contain ";".
    Code
      set_cookie("x", "a", "1", same_site = "None")
    Condition
      Error in `set_cookie()`:
      ! `same_site = "None"` needs `secure = TRUE`.

