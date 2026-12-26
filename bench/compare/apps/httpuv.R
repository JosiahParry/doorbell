source("data.R")
library(httpuv)

respond <- function(body, type) {
  list(status = 200L, headers = list(`Content-Type` = type), body = body)
}
text <- \(x) respond(x, "text/plain; charset=UTF-8")
json <- function(x) {
  body <- yyjsonr::write_json_str(x, auto_unbox = TRUE)
  respond(body, "application/json")
}

runServer(
  "127.0.0.1",
  port,
  list(
    # httpuv has no router, so the app matches paths itself.
    call = function(req) {
      path <- req$PATH_INFO
      if (path == "/text") {
        text("Hello world!")
      } else if (path == "/json") {
        json(person)
      } else if (path == "/cars") {
        json(cars)
      } else if (startsWith(path, "/users/")) {
        query <- sub("^\\?q=", "", req$QUERY_STRING)
        json(list(
          id = decodeURIComponent(sub("/users/", "", path, fixed = TRUE)),
          q = decodeURIComponent(query)
        ))
      } else if (path == "/sum") {
        body <- yyjsonr::read_json_raw(req$rook.input$read())
        json(list(total = sum(body$values)))
      } else if (path == "/slow") {
        promises::then(slow(), text)
      } else {
        list(status = 404L, headers = list(), body = "")
      }
    },
    staticPaths = list(`/static` = site)
  )
)
