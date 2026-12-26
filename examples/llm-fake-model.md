# llm-fake-model.R

A stand-in for a language model, for trying and testing an app without a key or a bill. It answers the OpenAI chat completions API: a stream of words, one answer, or data for a JSON Schema.

```r
# A stand-in for a language model, for trying and testing an app without a key
# or a bill. It answers the OpenAI chat completions API: a stream of words, one
# answer, or data for a JSON Schema.
#
#   Rscript -e 'source(system.file("examples/llm-fake-model.R", package = "doorbell"))'
#
# From another R session:
#
#   chat <- ellmer::chat_openai_compatible(
#     "http://127.0.0.1:8081/v1",
#     model = "fake",
#     credentials = \() "none"
#   )
#   chat$chat("Hello")

library(doorbell)

# Repeat the question and count, to show that the app sends the conversation.
write_answer <- function(messages) {
  questions <- messages$content[messages$role == "user"]
  last <- questions[[length(questions)]]
  text <- if (is.data.frame(last)) paste(last$text, collapse = " ") else last
  paste0("You said \"", text, "\". That was question ", length(questions), ".")
}

# Send a word every 50 milliseconds, as a model does.
stream_words <- function(text) {
  words <- strsplit(text, "(?<= )", perl = TRUE)[[1]]
  stream_events(function(stream) {
    send <- function(delta, reason = NULL) {
      choice <- list(index = 0L, delta = delta, finish_reason = reason)
      stream$send(list(id = "fake", choices = list(choice)))
    }
    send_next <- function() {
      if (!stream$is_open()) {
        message("The client left with ", length(words), " words to go")
      } else if (length(words) > 0) {
        send(list(content = words[[1]]))
        words <<- words[-1]
        later::later(send_next, 0.05)
      } else {
        send(setNames(list(), character()), reason = "stop")
        stream$send("[DONE]")
        stream$close()
      }
    }
    send_next()
  })
}

# Something of the right type for each field.
fill_schema <- function(schema) {
  switch(
    schema$type,
    object = lapply(schema$properties, fill_schema),
    array = list(fill_schema(schema$items)),
    integer = 1L,
    number = 1.5,
    boolean = TRUE,
    if (is.null(schema$enum)) "text" else schema$enum[[1]]
  )
}

complete <- function(req) {
  body <- req$body
  schema <- body$response_format$json_schema$schema
  text <- if (is.null(schema)) {
    write_answer(body$messages)
  } else {
    yyjsonr::write_json_str(fill_schema(schema), auto_unbox = TRUE)
  }
  if (isTRUE(body$stream)) {
    return(stream_words(text))
  }
  answer <- list(role = "assistant", content = text)
  choice <- list(index = 0L, message = answer, finish_reason = "stop")
  list(id = "fake", choices = list(choice))
}

app <- router() |> route_post("/v1/chat/completions", complete)

serve(app, port = 8081)
```

