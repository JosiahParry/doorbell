# llm-chat.R

A chat with a language model. The answer streams to the browser as the model writes it, each visitor has a conversation, and the key stays on the server.

```r
# A chat with a language model. The answer streams to the browser as the model
# writes it, each visitor has a conversation, and the key stays on the server.
#
# Start llm-fake-model.R in one terminal, and this app in another:
#
#   Rscript -e 'source(system.file("examples/llm-chat.R", package = "doorbell"))'
#
# Open http://127.0.0.1:8080. For a real model, set MODEL_URL, MODEL_NAME, and
# MODEL_API_KEY, or use another function from ellmer in new_chat().
#
# The packages: install.packages(c("coro", "ellmer")) and
# pak::pak("ricochet-rs/basecoat").

library(doorbell)
library(basecoat)
library(ellmer)
library(htmltools)

# Don't retry, because ellmer blocks R in the pause between two tries.
options(ellmer_max_tries = 1)

new_chat <- function() {
  chat_openai_compatible(
    base_url = Sys.getenv("MODEL_URL", "http://127.0.0.1:8081/v1"),
    model = Sys.getenv("MODEL_NAME", "fake"),
    credentials = \() Sys.getenv("MODEL_API_KEY", "none"),
    system_prompt = "Answer in a few sentences."
  )
}

# The conversations -----------------------------------------------------------

# They stay in memory until R stops. The session has only the visitor's id.
conversations <- new.env()

find_conversation <- function(req) {
  id <- req$session$visitor
  if (is.null(id)) {
    abort_request(400L, "Open the page first.\n")
  }
  if (is.null(conversations[[id]])) {
    conversation <- list(chat = new_chat(), question = NULL, is_busy = FALSE)
    conversations[[id]] <- list2env(conversation)
  }
  conversations[[id]]
}

# Keep the question, and send the HTML for it and for the answer to come.
ask_question <- function(req) {
  conversation <- find_conversation(req)
  text <- if (is.list(req$body)) req$body$text
  if (!rlang::is_string(text) || !nzchar(text) || nchar(text) > 4000) {
    abort_request(422L, "Write a question of up to 4,000 characters.\n")
  }
  if (conversation$is_busy) {
    abort_request(409L, "Wait for the last answer.\n")
  }
  conversation$question <- text
  tagList(show_message("user", text), show_message("assistant", ""))
}

stream_answer <- function(req) {
  conversation <- find_conversation(req)
  question <- conversation$question
  # After an empty response, the browser doesn't connect again.
  if (is.null(question) || conversation$is_busy) {
    return(NULL)
  }
  conversation$question <- NULL
  conversation$is_busy <- TRUE
  # ellmer blocks R until the model starts to answer. After that, R can process
  # other requests between the words.
  stream_events(coro::async(function(stream) {
    on.exit(conversation$is_busy <- FALSE)
    # Stop the model if the visitor leaves, because you pay for every word.
    controller <- stream_controller()
    stream$on_close(\() controller$cancel())
    answer <- conversation$chat$stream_async(question, controller = controller)
    for (words in coro::await_each(answer)) {
      await(stream$send(words, event = "words"))
    }
    await(stream$send("", event = "done"))
  }))
}

# The page --------------------------------------------------------------------

show_message <- function(role, text) {
  if (role == "user") {
    bc_message(bc_bubble(text, align = "end"), align = "end")
  } else {
    bc_message(bc_bubble(
      p(class = "whitespace-pre-wrap", text),
      variant = "muted"
    ))
  }
}

script <- "
const list = document.querySelector('ol');
const form = document.querySelector('form');
const stop = document.querySelector('#stop');

form.addEventListener('submit', async (event) => {
  event.preventDefault();
  const body = new URLSearchParams(new FormData(form));
  const response = await fetch('/questions', { method: 'POST', body });
  const text = await response.text();
  if (!response.ok) return alert(text);
  form.reset();
  list.insertAdjacentHTML('beforeend', text);

  const answer = list.lastElementChild.querySelector('p');
  const events = new EventSource('/answer');
  const finish = () => { events.close(); stop.disabled = true; };
  stop.disabled = false;
  stop.onclick = finish;
  events.addEventListener('words', (event) => {
    // Text, never HTML, because nobody knows what a model writes.
    answer.textContent += event.data;
    answer.scrollIntoView({ block: 'end' });
  });
  events.addEventListener('done', finish);
  events.onerror = () => {
    finish();
    answer.textContent += ' (The answer stopped.)';
  };
});
"

show_page <- function(req) {
  visitor <- req$session$visitor
  turns <- if (!is.null(visitor)) find_conversation(req)$chat$get_turns()
  page <- bc_page(
    div(
      class = "mx-auto flex w-full max-w-2xl flex-col gap-6 p-8",
      h1(class = "text-3xl font-semibold", "Ask a question"),
      bc_message_list(lapply(turns, \(turn) {
        show_message(turn@role, turn@text)
      })),
      tags$form(
        class = "flex gap-2",
        bc_input(
          name = "text",
          aria_label = "Question",
          placeholder = "Question",
          required = TRUE
        ),
        bc_button("Send", type = "submit"),
        bc_button("Stop", id = "stop", variant = "outline", disabled = NA)
      )
    ),
    tags$script(HTML(script)),
    title = "Chat"
  )
  # A random name for a new visitor.
  response(page, content_type = "text/html") |>
    set_session(visitor = visitor %||% create_session_key())
}

app <- router() |>
  add_sessions() |>
  route_get("/", show_page) |>
  route_post("/questions", ask_question) |>
  route_get("/answer", stream_answer) |>
  route_static("/basecoat", system.file("basecoat", package = "basecoat"))

serve(app, port = 8080)
```

