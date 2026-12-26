source("data.R")
library(fiery)

text <- function(response, body) {
  response$status <- 200L
  response$type <- "text/plain"
  response$body <- body
  FALSE
}
write_json <- reqres::format_json(auto_unbox = TRUE)
json <- function(response, body) {
  response$status <- 200L
  response$body <- body
  response$format(json = write_json)
  FALSE
}
read_json <- reqres::parse_json()

routes <- routr::Route$new()
routes$add_handler("get", "/text", \(request, response, keys, ...) {
  text(response, "Hello world!")
})
routes$add_handler("get", "/json", \(request, response, keys, ...) {
  json(response, person)
})
routes$add_handler("get", "/cars", \(request, response, keys, ...) {
  json(response, cars)
})
routes$add_handler("get", "/users/:id", \(request, response, keys, ...) {
  json(response, list(id = keys$id, q = request$query$q))
})
routes$add_handler("post", "/sum", \(request, response, keys, ...) {
  request$parse(json = read_json)
  json(response, list(total = sum(request$body$values)))
})
routes$add_handler("get", "/session/visits", \(request, response, keys, ...) {
  visits <- request$session$visits
  visits <- if (is.null(visits)) 1 else visits + 1
  request$session$visits <- visits
  text(response, paste("Visits:", visits))
})
routes$add_handler("get", "/slow", \(request, response, keys, ...) {
  promises::then(slow(), \(value) text(response, value))
})

app <- Fire$new(host = "127.0.0.1", port = port)
app$key <- key
app$session_cookie_settings <- reqres::session_cookie()
app$serve_static("/static", site)
app$attach(routr::RouteStack$new(routes = routes))
app$ignite(silent = TRUE)
