source("data.R")
library(ambiorix)

app <- Ambiorix$new(host = "127.0.0.1", port = port, log = FALSE)
app$get("/text", \(req, res) res$text("Hello world!"))
app$get("/json", \(req, res) res$json(person))
app$get("/cars", \(req, res) res$json(cars))
app$get("/users/:id", \(req, res) {
  res$json(list(id = req$params$id, q = req$query$q))
})
app$post("/sum", \(req, res) {
  body <- parse_json(req)
  res$json(list(total = sum(body$values)))
})
app$get("/slow", \(req, res) promises::then(slow(), res$text))
app$static(site, "static")
app$start(open = FALSE)
