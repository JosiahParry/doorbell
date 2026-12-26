# Language models and MCP

The examples need the ellmer package, and run without a key against `examples/llm-fake-model.R`.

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
      stream$send(word, event = "words")
    }
    stream$send("", event = "done")
  }))
}

app <- router() |> route_get("/answer", answer)
```

- You write `new_chat()`, which returns an ellmer chat such as `ellmer::chat_openai()`.
- Make a chat for each conversation. One chat for the whole app mixes what people say.
- Keep the key on the server, in an environment variable.
- `EventSource` connects again when a stream ends, so close it in the browser on `done`.
- Show the answer with `textContent`, never `innerHTML`.
- `stream_async()` stops R until the model begins to answer, and while ellmer waits to try again.
  Set `options(ellmer_max_tries = 1)`.
  `chat_async()` and `chat_structured_async()` never stop R, and return a promise with the whole answer.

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

The promise becomes the JSON response.
A model can be wrong, so check the values before you store them.

## Offer tools with MCP

- `examples/mcp.R` adds `/mcp` to an app, next to its other routes and behind a token.
  Copy its protocol section, and write your own `tools`.
  It answers the current protocol, 2026-07-28, and older clients that send `initialize`.
- `examples/mcp-mcptools.R` runs `mcptools::mcp_server(type = "http")` on doorbell.
  Use it if the tools are the whole app and only programs on the same computer connect.
  It needs `mask_httpuv("httpuv")`, because mcptools calls httpuv with `::`.

For both:

- A model writes the arguments. Check them in the tool, and never put them in SQL or `eval()`.
- Return text, or JSON as a string.
- Use `docs = FALSE` on the route if the app has `add_openapi()`.

## Test without a provider

Start `examples/llm-fake-model.R` in another process, and point the app at it.
The two can't share a process, because `stream_async()` stops R while the model begins to answer.
