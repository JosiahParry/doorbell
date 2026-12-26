# dashboard.R

A dashboard that updates itself. R measures once a second, and an event channel sends the numbers to every open page.

```r
# A dashboard that updates itself. R measures once a second, and an event
# channel sends the numbers to every open page.
#
#   Rscript -e 'source(system.file("examples/dashboard.R", package = "doorbell"))'
#
# Open http://127.0.0.1:8080.
#
# The packages: pak::pak("ricochet-rs/basecoat").

library(doorbell)
library(basecoat)
library(htmltools)

updates <- event_channel()

# Invented numbers. Query a database or read a sensor here.
measure <- function(last) {
  list(
    orders = rpois(1, 40),
    wait = max(1, last$wait + rnorm(1)),
    stock = if (last$stock < 20) 500 else last$stock - rpois(1, 4)
  )
}

# The last minute, so that a new visitor sees a full chart at once.
history <- list(list(orders = 40, wait = 12, stock = 500))

# Catch an error, so that the next update still comes a second later.
update <- function() {
  tryCatch(send_numbers(), error = \(e) message(conditionMessage(e)))
  later::later(update, 1)
}

send_numbers <- function() {
  history <<- tail(c(history, list(measure(history[[length(history)]]))), 60)
  updates$publish(lapply(
    c(orders = "orders", wait = "wait", stock = "stock"),
    \(name) I(vapply(history, `[[`, 0, name))
  ))
}
update()

number_card <- function(id, title, unit, color) {
  bc_card(
    bc_card_body(
      tags$div(
        id = id,
        class = "flex flex-col gap-2",
        tags$div(class = "text-muted-foreground text-sm", title),
        tags$div(
          tags$span(class = "number text-3xl font-semibold tabular-nums", "–"),
          tags$span(class = "text-muted-foreground text-sm", unit)
        ),
        tags$svg(
          viewBox = "0 0 100 30",
          preserveAspectRatio = "none",
          class = "w-full",
          style = "height: 4rem",
          `aria-hidden` = "true",
          tags$polyline(
            fill = "none",
            stroke = color,
            `stroke-width` = 2,
            `vector-effect` = "non-scaling-stroke"
          )
        )
      )
    )
  )
}

script <- '
const draw = (id, values) => {
  const card = document.getElementById(id);
  const low = Math.min(...values);
  const range = Math.max(...values) - low || 1;
  const points = values.map((value, i) => {
    const x = (100 * i) / Math.max(values.length - 1, 1);
    return `${x},${28 - (26 * (value - low)) / range}`;
  });
  card.querySelector("polyline").setAttribute("points", points.join(" "));
  card.querySelector(".number").textContent = Math.round(values.at(-1));
};
const status = document.querySelector("#status");
const updates = new EventSource("/updates");
updates.addEventListener("message", (event) => {
  status.textContent = "Live";
  const series = JSON.parse(event.data);
  for (const id in series) draw(id, series[id]);
});
updates.addEventListener("error", () => {
  status.textContent = "Connecting";
});
'

show_page <- function() {
  body <- bc_page_navbar(
    tags$div(
      class = "mx-auto flex flex-col gap-6 p-8",
      style = "max-width: 64rem",
      tags$div(
        class = "flex items-center justify-between",
        tags$h1(class = "text-3xl font-semibold", "Kitchen"),
        bc_badge("Connecting", id = "status", variant = "secondary")
      ),
      tags$div(
        class = "grid gap-4 sm:grid-cols-3",
        number_card("orders", "Orders", "a minute", "#2563eb"),
        number_card("wait", "Waiting time", "minutes", "#d97706"),
        number_card("stock", "Bread left", "loaves", "#059669")
      )
    ),
    tags$script(HTML(script)),
    title = "doorbell",
    href = "/"
  )
  response(bc_page(body, title = "Kitchen"), content_type = "text/html")
}

app <- router() |>
  route_get("/", show_page) |>
  route_get("/updates", updates) |>
  route_static("/basecoat", system.file("basecoat", package = "basecoat"))

serve(app, port = 8080)
```

