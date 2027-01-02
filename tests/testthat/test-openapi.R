read_openapi <- function(server, path = "/openapi.json", ...) {
  yyjsonr::read_json_str(ask(server, path, ...)$body, arr_of_objs_to_df = FALSE)
}

test_that("add_openapi() documents what the router knows", {
  list_tasks <- function() "never called"
  s <- local_app(
    router() |>
      add_openapi("Tasks", version = "2.0.0") |>
      # Added after add_openapi().
      route_get("/tasks", list_tasks) |>
      route_get("/tasks/{id}", \(req) "never called") |>
      route_get("/files/{*path}", \(req) "never called") |>
      route_get("/health", "ok") |>
      route_get("/news", event_channel())
  )
  r <- ask(s, "/openapi.json")
  expect_identical(r$headers$`content-type`, "application/json")
  x <- read_openapi(s)
  expect_identical(x$openapi, "3.1.0")
  expect_identical(x$info, list(title = "Tasks", version = "2.0.0"))
  expect_named(
    x$paths,
    c("/tasks", "/tasks/{id}", "/files/{path}", "/health", "/news")
  )
  expect_identical(x$paths$`/tasks`$get$summary, "List tasks")
  expect_identical(x$paths$`/tasks`$get$operationId, "list_tasks")
  expect_null(x$paths$`/tasks/{id}`$get$summary)
  id <- x$paths$`/tasks/{id}`$get$parameters[[1]]
  expect_identical(id[c("name", "in")], list(name = "id", `in` = "path"))
  expect_named(x$paths$`/health`$get$responses$`200`$content, "text/plain")
  expect_named(x$paths$`/news`$get$responses$`200`$content, "text/event-stream")
})

test_that("add_openapi() knows the type of a path parameter", {
  s <- local_app(
    router() |>
      route_get("/a/{i:int}/{d:dbl}/{c:chr}/{x}", \(req) NULL) |>
      #' @param i # The number
      #' @param d 2L
      route_get("/b/{i:int}/{d:dbl}", \(req) "b") |>
      add_openapi("Types")
  )
  paths <- read_openapi(s)$paths
  expect_named(paths, c("/a/{i}/{d}/{c}/{x}", "/b/{i}/{d}"))
  types <- \(x) vapply(x$get$parameters, \(p) p$schema$type, "")
  expect_identical(
    types(paths[[1]]),
    c("integer", "number", "string", "string")
  )
  expect_identical(types(paths[[2]]), c("integer", "number"))
  expect_identical(paths[[2]]$get$parameters[[1]]$description, "The number")
})

test_that("an example must fit the type in the path", {
  expect_snapshot(
    error = TRUE,
    local_app(
      router() |>
        #' @param id "a1"
        route_get("/c/{id:int}", \(req) "c") |>
        add_openapi("Types")
    )
  )
})

test_that("some routes stay out", {
  s <- local_app(
    router() |>
      route_get("/hidden", "x", docs = FALSE) |>
      route_websocket("/socket", \(ws) NULL) |>
      route_static("/files", test_path("apps/content")) |>
      route_fallback(\() "x") |>
      add_openapi("Empty")
  )
  expect_match(ask(s, "/openapi.json")$body, '"paths":{}', fixed = TRUE)
  expect_identical(ask(s, "/hidden")$body, "x")
})

test_that("a comment adds to what the router knows", {
  add <- function(req) NULL
  sizes <- c(1, 2)
  s <- local_app(
    router() |>
      #' Add a thing
      #'
      #' More *text*,
      #' on two lines.
      #'
      #' And a paragraph.
      #' @param room "attic" # Where it goes
      #' @query n 1L
      #' @body list(name = "a", sizes = sizes)
      #' @returns 201 data.frame(
      #'   x = 1:2
      #' )
      #' @returns 204
      #' @error 400 "Bad" # The name is missing
      #' @tag things
      #' @deprecated
      route_post("/rooms/{room}", add) |>
      #* For packages
      route_get("/star", \() "a") |>
      add_openapi("Things")
  )
  paths <- read_openapi(s)$paths
  expect_identical(paths$`/star`$get$summary, "For packages")
  x <- paths$`/rooms/{room}`$post
  expect_identical(x$summary, "Add a thing")
  expect_identical(
    x$description,
    "More *text*,\non two lines.\n\nAnd a paragraph."
  )
  expect_identical(x$operationId, "add")
  expect_true(x$deprecated)
  expect_identical(unlist(x$tags), "things")
  expect_identical(vapply(x$parameters, `[[`, "", "name"), c("room", "n"))
  expect_identical(x$parameters[[1]]$description, "Where it goes")
  expect_identical(x$parameters[[1]]$example, "attic")
  expect_identical(x$parameters[[2]]$schema$type, "integer")
  body <- x$requestBody$content$`application/json`
  expect_identical(body$schema$properties$sizes$type, "array")
  expect_identical(body$example$name, "a")
  expect_identical(
    x$responses$`201`$content$`application/json`$schema$items$properties$x$type,
    "integer"
  )
  expect_identical(x$responses$`204`, list(description = "No Content"))
  expect_named(x$responses$`400`$content, "text/plain")
  expect_identical(x$responses$`400`$description, "The name is missing")
})

test_that("a tag can have a content type, and a status several", {
  s <- local_app(
    router() |>
      #' @body list(a = 1L) # The rows
      #' @body("text/csv") "a\n1\n"
      #' @returns 42L
      #' @returns("image/png")
      #' @returns 201
      #' @error 404 list(error = "None") # No such thing
      #' @error("text/html; charset=utf-8") 404
      #' @error('text/csv') 500 mtcars
      route_post("/things", \(req) "a") |>
      add_openapi("Types")
  )
  x <- read_openapi(s)$paths$`/things`$post
  expect_identical(x$requestBody$description, "The rows")
  expect_named(x$requestBody$content, c("application/json", "text/csv"))
  expect_identical(x$requestBody$content$`text/csv`$example, "a\n1\n")
  expect_named(x$responses, c("200", "201", "404", "500"))
  ok <- x$responses$`200`
  expect_identical(ok$description, "OK")
  expect_named(ok$content, c("application/json", "image/png"))
  expect_identical(ok$content$`application/json`$example, 42L)
  expect_length(ok$content$`image/png`, 0)
  expect_identical(x$responses$`201`, list(description = "Created"))
  expect_identical(x$responses$`404`$description, "No such thing")
  expect_named(x$responses$`404`$content, c("application/json", "text/html"))
  expect_named(x$responses$`500`$content, "text/csv")
})

test_that("Rscript and source() keep the comments", {
  skip_if_not_installed("callr")
  dir <- withr::local_tempdir()
  app <- file.path(dir, "my app.R")
  path <- getNamespaceInfo("doorbell", "path")
  load <- if (!file.exists(file.path(path, "Meta"))) {
    sprintf("pkgload::load_all('%s', compile = FALSE, quiet = TRUE)", path)
  }
  writeLines(
    c(
      load,
      "list_cars <- function() mtcars",
      "app <- doorbell::router() |>",
      "  #' All the cars",
      "  doorbell::route_get('/cars', list_cars) |>",
      "  doorbell::add_openapi('Cars')",
      "x <- doorbell:::add_described_routes(app)",
      "print(x$routes[[2]]$handler)"
    ),
    app
  )
  expect_match(
    callr::rscript(app, show = FALSE)$stdout,
    "All the cars"
  )
  code <- withr::local_tempfile(lines = sprintf("source('%s')", app))
  expect_match(
    callr::rscript(code, show = FALSE)$stdout,
    "All the cars"
  )
})

test_that("the line tells two routes with the same code apart", {
  one <- router() |>
    #' One
    route_get("/", \() "a")
  two <- router() |>
    #' Two
    route_get("/", \() "a")
  s <- local_app(
    router() |>
      nest_router("/one", one) |>
      nest_router("/two", two) |>
      add_openapi("Both")
  )
  paths <- read_openapi(s)$paths
  expect_identical(paths$`/one`$get$summary, "One")
  expect_identical(paths$`/two`$get$summary, "Two")
})

test_that("an empty line below a comment gets a warning", {
  # The formatter would remove the empty line from this file.
  file <- withr::local_tempfile(
    lines = c(
      "app <- router() |>",
      "  #' Ignored",
      "",
      "  route_get('/apart', \\() 'a') |>",
      "  add_openapi('Apart')"
    )
  )
  source(file, local = TRUE)
  expect_warning(s <- local_app(app), "Remove the empty line")
  expect_null(read_openapi(s)$paths$`/apart`$get$summary)
})

test_that("a route without its code gets a warning", {
  # The code isn't in this file as such.
  app <- eval(str2lang("route_get(router(), '/lost', 'a')")) |>
    add_openapi("Lost")
  expect_warning(s <- local_app(app), "Can't find the code")
  expect_named(read_openapi(s)$paths, "/lost")
  # Printing doesn't read the comments.
  expect_no_warning(expect_output(print(app), "/openapi.json"))
})

test_that("a protected fixed response doesn't leak its value", {
  s <- local_app(
    router() |>
      route_get("/key", "tulip", layers = list(\() response("no", 401L))) |>
      add_openapi("Secrets")
  )
  expect_no_match(ask(s, "/openapi.json")$body, "tulip")
  expect_no_match(ask(s, "/docs")$body, "tulip")
})

test_that("layers protect the document and the page", {
  s <- local_app(
    router() |>
      add_openapi(
        "Private",
        layers = list(\(req) {
          if (is.null(req$header("x-key"))) response("no", 401L)
        })
      )
  )
  for (path in c("/openapi.json", "/docs")) {
    expect_identical(ask(s, path)$status, 401L)
    expect_identical(ask(s, path, headers = list(`x-key` = "a"))$status, 200L)
  }
})

test_that("the page is optional and escapes what it shows", {
  s <- local_app(
    router() |> add_openapi("T", path = "/api.json", page = NULL)
  )
  expect_identical(ask(s, "/api.json")$status, 200L)
  expect_identical(ask(s, "/docs")$status, 404L)

  s <- local_app(router() |> add_openapi("</script><b>"))
  page <- ask(s, "/docs")$body
  expect_no_match(page, "</script><b>", fixed = TRUE)
  expect_no_match(page, "<title></", fixed = TRUE)
})

test_that("nest_router() groups routes and refuses add_openapi()", {
  users <- router() |>
    route_get("/", \() "a") |>
    #' @tag other
    route_get("/x", \() "a")
  s <- local_app(router() |> nest_router("/users", users) |> add_openapi("U"))
  paths <- read_openapi(s)$paths
  expect_identical(unlist(paths$`/users`$get$tags), "users")
  expect_identical(unlist(paths$`/users/x`$get$tags), "other")
  expect_snapshot(
    nest_router(router(), "/a", router() |> add_openapi("A")),
    error = TRUE
  )
})

test_that("a handler on two routes has no operationId", {
  h <- function() "a"
  s <- local_app(
    router() |> route(c("GET", "POST"), "/", h) |> add_openapi("Two")
  )
  expect_no_match(ask(s, "/openapi.json")$body, "operationId")
})

test_that("schemas match the JSON that doorbell writes", {
  types <- function(x) json_schema(x)$type
  expect_identical(types(1L), "integer")
  expect_identical(types(1), "number")
  expect_identical(types(NA), "boolean")
  expect_identical(types("a"), "string")
  expect_identical(types(Sys.Date()), "string")
  expect_identical(types(factor("a")), "string")
  expect_identical(types(I("a")), "array")
  expect_identical(types(c("a", "b")), "array")
  expect_identical(types(list()), "array")
  expect_identical(types(list(a = 1)), "object")
  expect_identical(json_schema(NULL), empty_object)
  expect_identical(json_schema(mtcars[0, ])$items$properties$mpg$type, "number")
})

test_that("mistakes in docs are errors", {
  start <- function(app) add_described_routes(add_openapi(app, "Mistakes"))
  expect_snapshot(error = TRUE, {
    router() |> route_get("/", "a", docs = "text")
  })
  wrong_tag <- router() |>
    #' @response 200
    route_get("/a", \() "a")
  wrong_param <- router() |>
    #' @param n 1L
    route_get("/b", \() "b")
  wrong_status <- router() |>
    #' @error ok 1
    route_get("/c", \() "c")
  error_returned <- router() |>
    #' @returns 404 "No"
    route_get("/f", \() "f")
  typed_query <- router() |>
    #' @query("text/csv") n 1
    route_get("/g", \() "g")
  wrong_code <- router() |>
    #' @query n 1 2
    route_get("/d", \() "d")
  fails <- router() |>
    #' @query n no_such_object
    route_get("/e", \() "e")
  expect_snapshot(error = TRUE, {
    start(wrong_tag)
    start(wrong_param)
    start(wrong_status)
    start(error_returned)
    start(typed_query)
    start(wrong_code)
    start(fails)
  })
})

test_that("add_openapi() knows the content type of a route", {
  s <- local_app(
    router() |>
      route_get("/plain", \() "a,b", content_type = "text/csv") |>
      #' @returns "a,b"
      route_get("/example", \() "a,b", content_type = "text/csv") |>
      #' @returns("image/png")
      route_get("/other", \() "a,b", content_type = "text/csv") |>
      #' @returns 204
      route_get("/empty", \() NULL, content_type = "text/csv") |>
      add_openapi("Types")
  )
  paths <- read_openapi(s)$paths
  content <- \(path) paths[[path]]$get$responses$`200`$content
  expect_named(content("/plain"), "text/csv")
  expect_identical(content("/example")$`text/csv`$example, "a,b")
  expect_named(content("/other"), "image/png")
  expect_null(paths$`/empty`$get$responses$`204`$content)
})
