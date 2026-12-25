# respond() sets the content type for its body

    Code
      respond("hi", 201L)
    Output
      <response 201>
        Content-Type: text/plain; charset=UTF-8
      
      hi
    Code
      respond(as.raw(1))
    Output
      <response 200>
        Content-Type: application/octet-stream
      
      
    Code
      respond()
    Output
      <response 200>
    Code
      respond("a,b", headers = list(`content-type` = "text/csv"))
    Output
      <response 200>
        content-type: text/csv
      
      a,b
    Code
      respond_json(list(a = 1, b = c("x", "y")), auto_unbox = FALSE)
    Output
      <response 200>
        Content-Type: application/json
      
      {"a":[1.0],"b":["x","y"]}
    Code
      respond_html("<p>")
    Output
      <response 200>
        Content-Type: text/html; charset=UTF-8
      
      <p>
    Code
      redirect("/next", 303L)
    Output
      <response 303>
        Location: /next

# respond() and friends validate their input

    Code
      respond(list(1))
    Condition
      Error in `respond()`:
      ! `body` must be a character vector, a raw vector or `NULL`, not a list.
    Code
      respond("x", 42L)
    Condition
      Error in `respond()`:
      ! `status` must be a whole number between 200 and 599, not the number 42.
    Code
      respond("x", headers = list("no name"))
    Condition
      Error in `respond()`:
      ! `headers` must have names.
    Code
      respond_file("no-such-file")
    Condition
      Error in `respond_file()`:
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

