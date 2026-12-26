# llm-extract.R

An API that turns text into data with a language model.

```r
# An API that turns text into data with a language model.
#
# Start llm-fake-model.R in one terminal, and this app in another:
#
#   Rscript -e 'source(system.file("examples/llm-extract.R", package = "doorbell"))'
#
#   curl localhost:8080/orders -H 'content-type: text/plain' \
#     -d 'Ann here. Please send me 3 kettles.'
#
# The fake model returns made-up values of the right types. For a real one, set
# MODEL_URL, MODEL_NAME, and MODEL_API_KEY.
#
# The package: install.packages("ellmer").

library(doorbell)
library(ellmer)

new_chat <- function() {
  chat_openai_compatible(
    base_url = Sys.getenv("MODEL_URL", "http://127.0.0.1:8081/v1"),
    model = Sys.getenv("MODEL_NAME", "fake"),
    credentials = \() Sys.getenv("MODEL_API_KEY", "none"),
    system_prompt = "Read the order in the message."
  )
}

order <- type_object(
  customer = type_string("Who orders.", required = FALSE),
  product = type_string("What they want."),
  quantity = type_integer("How many.")
)

# This returns a promise, so R answers other requests while the model works.
read_order <- function(req) {
  text <- req$body
  if (!rlang::is_string(text) || nchar(text) > 10000) {
    abort_request(422L, list(error = "Send up to 10,000 characters of text"))
  }
  # A new chat for each request, so that orders don't mix.
  new_chat()$chat_structured_async(text, type = order)
}

show_error <- function(error) {
  message("The model failed: ", conditionMessage(error))
  response(list(error = "The model is not available"), status = 502L)
}

app <- router() |>
  route_post(
    "/orders",
    read_order,
    docs = describe_route(
      body = "Ann here. Please send me 3 kettles.",
      responses = list(
        "200" = list(customer = "Ann", product = "kettle", quantity = 3L)
      )
    )
  ) |>
  set_error_handler(show_error) |>
  add_openapi("Orders")

serve(app, port = 8080)
```

