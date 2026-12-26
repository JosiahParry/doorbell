# A JSON API for a list of tasks.
#
#   Rscript -e 'source(system.file("examples/api.R", package = "doorbell"))'
#
#   curl localhost:8080/tasks
#   curl localhost:8080/tasks -H 'content-type: application/json' \
#     -d '{"title": "Water the plants"}'
#   curl -X PATCH localhost:8080/tasks/1
#   curl -X DELETE localhost:8080/tasks/1

library(doorbell)

tasks <- new.env()
next_id <- 1L

# What the documentation shows. The handlers send the errors too.
example <- list(id = 1L, title = "Water the plants", done = FALSE)
no_task <- list(error = "No such task")
no_title <- list(error = "`title` must be a string")

find_task <- function(req) {
  task <- tasks[[req$params$id]]
  if (is.null(task)) {
    abort_request(404L, no_task)
  }
  task
}

list_tasks <- function(req) {
  all <- unname(mget(sort(ls(tasks)), envir = tasks))
  if (identical(req$query$open, "true")) {
    all <- Filter(\(task) !task$done, all)
  }
  all
}

add_task <- function(req) {
  body <- req$body
  if (!is.list(body) || !rlang::is_string(body$title)) {
    abort_request(422L, no_title)
  }
  task <- list(id = next_id, title = body$title, done = FALSE)
  assign(as.character(next_id), task, envir = tasks)
  next_id <<- next_id + 1L
  response(task, status = 201L) |>
    set_header("Location", paste0("/tasks/", task$id))
}

finish_task <- function(req) {
  task <- find_task(req)
  task$done <- TRUE
  assign(req$params$id, task, envir = tasks)
  task
}

delete_task <- function(req) {
  find_task(req)
  rm(list = req$params$id, envir = tasks)
}

show_error <- function(req, error) {
  message(req$path(), ": ", conditionMessage(error))
  response(list(error = "Something broke"), status = 500L)
}

app <- router() |>
  route_get(
    "/tasks",
    list_tasks,
    docs = describe_route(
      query = list(open = TRUE),
      responses = list("200" = list(example))
    )
  ) |>
  route_post(
    "/tasks",
    add_task,
    docs = describe_route(
      body = list(title = "Water the plants"),
      responses = list("201" = example, "422" = no_title)
    )
  ) |>
  route_get(
    "/tasks/{id}",
    find_task,
    docs = describe_route(responses = list("200" = example, "404" = no_task))
  ) |>
  route_patch(
    "/tasks/{id}",
    finish_task,
    docs = describe_route(
      "Mark a task as done",
      responses = list("200" = example, "404" = no_task)
    )
  ) |>
  route_delete(
    "/tasks/{id}",
    delete_task,
    docs = describe_route(responses = list("204" = NULL, "404" = no_task))
  ) |>
  set_error_handler(show_error) |>
  add_openapi("Tasks")

serve(app, port = 8080)
