# Language models and MCP

To run the examples without a key, install the ellmer package and start `examples/llm-fake-model.R`.

## Stream an answer

`examples/llm-chat.R` is the complete app: a page, a conversation for each visitor, and a stop button.
Its core:

```r
answer <- function(req) {
  question <- req$query$q
  if (!rlang::is_string(question)) {
    abort_request(400L)
  }
  chat <- new_chat()
  stream_events(coro::async(function(stream) {
    controller <- ellmer::stream_controller()
    stream$on_close(\() controller$cancel())
    words <- chat$stream_async(question, controller = controller)
    for (word in coro::await_each(words)) {
      await(stream$send(word, event = "words"))
    }
    await(stream$send("", event = "done"))
  }))
}

app <- router() |> route_get("/answer", answer)
```

- You write `new_chat()`, which returns an ellmer chat such as `ellmer::chat_openai()`.
- Make a chat for each conversation. With one chat for the whole app, all visitors are in the same conversation.
- Keep the key on the server, in an environment variable.
- `EventSource` connects again when a stream ends, so close it in the browser on `done`.
- Show the answer with `textContent`, never `innerHTML`.
- `stream_async()` blocks R until the model starts to answer, and between retries.
  Set `options(ellmer_max_tries = 1)`.
  `chat_async()` and `chat_structured_async()` never block R, and return a promise with the whole answer.

## Turn text into data

```r
order <- ellmer::type_object(
  product = ellmer::type_string("What they want."),
  quantity = ellmer::type_integer("How many.")
)

read_order <- function(req) {
  if (!rlang::is_string(req$body)) {
    abort_request(422L, list(error = "Send text"))
  }
  new_chat()$chat_structured_async(req$body, type = order)
}

app <- router() |> route_post("/orders", read_order)
```

doorbell sends the value of the promise as JSON.
A model can be wrong, so check the values before you store them.

## Offer tools with MCP

Write `@tool` in the comment above a route, and call `add_mcp()`:

```r
app <- router() |>
  #' Find cars that go far on a gallon of fuel
  #'
  #' @query mpg 30 # The fewest miles per gallon
  #' @tool
  route_get("/cars", find_cars) |>
  add_mcp("Cars", layers = list(check_token))
```

- The endpoint is `/mcp`. It supports the current protocol, 2026-07-28, and older clients that send `initialize`.
- The name of the tool is the name of the handler. For a lambda, write `@tool find_cars`.
- The arguments are `@param`, `@query`, and the fields of `@body`.
- The layers of the route run for each call, with the headers of the MCP request.
- A model writes the arguments. Check them in the handler, and never put them in SQL or `eval()`.
- Call `abort_request(400L, "`mpg` must be a number")` to tell the model what to change. It never sees the message of an R error.
- `examples/mcp.R` is a whole app.
- `examples/mcp-mcptools.R` runs `mcptools::mcp_server(type = "http")` on doorbell.
  Use it if the tools are the whole app and only programs on the same computer connect.
  Call `mask_httpuv("httpuv")` first, because mcptools calls httpuv with `::`.

## Test without a provider

Start `examples/llm-fake-model.R` in another process, and point the app at it.
You can't run both in one process, because `stream_async()` blocks R until the model starts to answer.
