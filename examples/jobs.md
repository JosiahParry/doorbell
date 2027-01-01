# jobs.R

Start long jobs from a page, and watch their progress. Work in batches in two R processes, and send every change to every open page with an event channel.

```r
# Start long jobs from a page, and watch their progress. Work in batches in two R
# processes, and send every change to every open page with an event channel.
#
#   Rscript -e 'source(system.file("examples/jobs.R", package = "doorbell"))'
#
# Open http://127.0.0.1:8080 and start three jobs.
#
# The packages: install.packages("mirai") and
# pak::pak("ricochet-rs/basecoat").

library(doorbell)
library(basecoat)
library(htmltools)

mirai::daemons(2)

jobs <- list()
changes <- event_channel()

# The work --------------------------------------------------------------------

# One batch, which runs in another process: estimate pi.
run_batch <- function(batch, points) {
  Sys.sleep(0.5)
  4 * mean(runif(points)^2 + runif(points)^2 <= 1)
}

is_running <- function(job) {
  is.null(job$error) && length(job$results) < job$batches
}

start_job <- function() {
  if (sum(vapply(jobs, is_running, NA)) >= 10) {
    abort_request(429L, "Wait for a job to finish.\n")
  }
  id <- paste0("job-", length(jobs) + 1)
  jobs[[id]] <<- list(id = id, batches = 10, results = numeric())
  changes$publish(job_card(jobs[[id]]))
  # mirai calls one of the two functions in this process after each batch.
  mirai::mirai_map(
    seq_len(10),
    run_batch,
    .args = list(points = 1e6),
    .promise = list(
      \(result) save_result(id, result),
      \(error) save_error(id, error)
    )
  )
  NULL
}

save_result <- function(id, result) {
  jobs[[id]]$results <<- c(jobs[[id]]$results, result)
  changes$publish(job_card(jobs[[id]]))
}

save_error <- function(id, error) {
  message(id, ": ", conditionMessage(error))
  jobs[[id]]$error <<- "A batch failed"
  changes$publish(job_card(jobs[[id]]))
}

# The page --------------------------------------------------------------------

job_card <- function(job) {
  done <- length(job$results)
  status <- if (!is.null(job$error)) {
    job$error
  } else if (is_running(job)) {
    paste(done, "of", job$batches, "batches")
  } else {
    paste("Pi is about", format(mean(job$results), digits = 6))
  }
  tags$div(
    id = job$id,
    bc_card(
      bc_card_body(
        tags$div(
          class = "flex flex-col gap-3",
          tags$div(
            class = "flex items-center justify-between",
            tags$span(class = "font-medium", sub("job-", "Job ", job$id)),
            tags$span(class = "text-muted-foreground text-sm", status)
          ),
          bc_progress(done, max = job$batches, label = job$id)
        )
      )
    )
  )
}

# Each event is the HTML of one card. It replaces the card with the same id.
script <- '
const list = document.querySelector("#jobs");
new EventSource("/changes").addEventListener("message", (event) => {
  const template = document.createElement("template");
  template.innerHTML = event.data;
  const card = template.content.firstElementChild;
  const old = document.getElementById(card.id);
  if (old) old.replaceWith(card); else list.prepend(card);
});
document.querySelector("#start").addEventListener("click", async () => {
  const response = await fetch("/jobs", { method: "POST" });
  if (!response.ok) alert(await response.text());
});
'

show_page <- function() {
  body <- bc_page_navbar(
    tags$div(
      class = "mx-auto flex max-w-2xl flex-col gap-6 p-8",
      tags$div(
        class = "flex items-center justify-between",
        tags$h1(class = "text-3xl font-semibold", "Jobs"),
        bc_button("Start a job", id = "start")
      ),
      tags$div(
        id = "jobs",
        class = "flex flex-col gap-4",
        unname(lapply(rev(jobs), job_card))
      )
    ),
    tags$script(HTML(script)),
    title = "doorbell",
    href = "/"
  )
  response(bc_page(body, title = "Jobs"), content_type = "text/html")
}

app <- router() |>
  route_get("/", show_page) |>
  route_get("/changes", changes) |>
  route_post("/jobs", start_job) |>
  route_static("/basecoat", system.file("basecoat", package = "basecoat"))

serve(app, port = 8080)
```

