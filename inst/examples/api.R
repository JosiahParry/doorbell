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

find_task <- function(id) {
  task <- tasks[[id]]
  if (is.null(task)) {
    abort_request(404L, list(error = "No such task"))
  }
  task
}

list_tasks <- function(query) {
  all <- unname(mget(sort(ls(tasks)), envir = tasks))
  if (identical(query$open, "true")) {
    all <- Filter(\(task) !task$done, all)
  }
  all
}

add_task <- function(body) {
  if (!is.list(body) || !rlang::is_string(body$title)) {
    abort_request(422L, list(error = "`title` must be a string"))
  }
  task <- list(id = next_id, title = body$title, done = FALSE)
  assign(as.character(next_id), task, envir = tasks)
  next_id <<- next_id + 1L
  respond_json(task, status = 201L) |>
    set_header("Location", paste0("/tasks/", task$id))
}

finish_task <- function(id) {
  task <- find_task(id)
  task$done <- TRUE
  assign(id, task, envir = tasks)
  task
}

delete_task <- function(id) {
  find_task(id)
  rm(list = id, envir = tasks)
}

app <- router() |>
  route_get("/tasks", list_tasks) |>
  route_post("/tasks", add_task) |>
  route_get("/tasks/{id}", find_task) |>
  route_patch("/tasks/{id}", finish_task) |>
  route_delete("/tasks/{id}", delete_task) |>
  route_error(\(error, req) {
    message(conditionMessage(error))
    respond_json(list(error = "Something broke"), status = 500L)
  })

serve(app, port = 8080)
