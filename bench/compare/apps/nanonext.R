source("data.R")
library(nanonext)

respond <- function(body, type) {
  list(status = 200L, headers = c(`Content-Type` = type), body = body)
}
text <- \(x) respond(x, "text/plain; charset=UTF-8")
json <- function(x) {
  body <- yyjsonr::write_json_str(x, auto_unbox = TRUE)
  respond(body, "application/json")
}

http_server(
  paste0("http://127.0.0.1:", port),
  list(
    handler("/text", \(req) text("Hello world!")),
    handler("/json", \(req) json(person)),
    handler("/cars", \(req) json(cars)),
    # nanonext matches a prefix, so the app reads the parameters itself.
    handler(
      "/users",
      \(req) {
        parts <- strsplit(req$uri, "?q=", fixed = TRUE)[[1]]
        json(list(
          id = utils::URLdecode(sub("/users/", "", parts[[1]], fixed = TRUE)),
          q = utils::URLdecode(parts[[2]])
        ))
      },
      prefix = TRUE
    ),
    handler(
      "/sum",
      \(req) {
        body <- yyjsonr::read_json_raw(req$body)
        json(list(total = sum(body$values)))
      },
      method = "POST"
    ),
    # A handler can't return a promise, but a stream can answer later.
    handler_stream("/slow", \(conn, req) {
      promises::then(slow(), \(x) {
        conn$set_header("Content-Type", "text/plain; charset=UTF-8")
        conn$send(x)
        conn$close()
      })
    }),
    handler_directory("/static", site)
  )
)$serve()
