read_openapi <- function(server, path = "/openapi.json", ...) {
  yyjsonr::read_json_str(ask(server, path, ...)$body, arr_of_objs_to_df = FALSE)
}

test_that("add_openapi() documents what the router knows", {
  list_tasks <- function() "never called"
  read_file <- function(req) "never called"
  s <- local_app(
    router() |>
      add_openapi("Tasks", version = "2.0.0") |>
      # Added after add_openapi().
      route_get("/tasks", list_tasks) |>
      route_get("/tasks/{id}", \(req) "never called") |>
      route_get("/files/{*path}", read_file) |>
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

test_that("describe_route() adds to what the router knows", {
  add <- function(req) NULL
  s <- local_app(
    router() |>
      route_post(
        "/rooms/{room}",
        add,
        docs = describe_route(
          "Add a thing",
          "More *text*",
          query = list(n = 1L),
          body = list(name = "a", sizes = c(1, 2)),
          responses = list(
            "201" = data.frame(x = 1:2),
            "204" = NULL,
            "400" = "Bad"
          ),
          tags = "things",
          deprecated = TRUE
        )
      ) |>
      add_openapi("Things")
  )
  x <- read_openapi(s)$paths$`/rooms/{room}`$post
  expect_identical(x$summary, "Add a thing")
  expect_identical(x$operationId, "add")
  expect_true(x$deprecated)
  expect_identical(vapply(x$parameters, `[[`, "", "name"), c("room", "n"))
  body <- x$requestBody$content$`application/json`
  expect_identical(body$schema$properties$sizes$type, "array")
  expect_identical(body$example$name, "a")
  expect_identical(
    x$responses$`201`$content$`application/json`$schema$items$properties$x$type,
    "integer"
  )
  expect_identical(x$responses$`204`, list(description = "No Content"))
  expect_named(x$responses$`400`$content, "text/plain")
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
  check <- function(req) {
    if (is.null(req$header("x-key"))) response("no", 401L)
  }
  s <- local_app(router() |> add_openapi("Private", layers = list(check)))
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
    route_get("/x", \() "a", docs = describe_route(tags = "other"))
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
  expect_snapshot(error = TRUE, {
    router() |> route_get("/", "a", docs = "text")
    describe_route(query = list(1))
    describe_route(responses = list(ok = 1))
  })
})
