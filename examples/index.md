# Examples

## Build an API

- [api.R](api.md): A JSON API for a list of tasks.
- [predict.R](predict.md): Predictions from a model as a JSON API. R fits the model once, when the app starts, and checks every request before it predicts.
- [duckdb.R](duckdb.md): Query a Parquet file with DuckDB, and send the rows as JSON, CSV, or Arrow.
- [proxy.R](proxy.md): Call another API without blocking R. The page or program that uses this API never sees the other one, and doorbell remembers each answer for ten minutes.
- [webhook.R](webhook.md): Receive a webhook. The sender signs each body with a secret that you share, in the way that GitHub does. A layer refuses a body with a wrong signature.

## Build a web page

- [crud.R](crud.md): List, add, edit, and delete rows of a SQLite table, with a page and a form.
- [upload.R](upload.md): Upload a CSV file and see what is in it, and download a data frame as CSV.
- [plot.R](plot.md): A ggplot2 plot as PNG or SVG. R draws each plot once, and doorbell answers from memory for the next five minutes.
- [htmx.R](htmx.md): Search as you type and change one row, without writing JavaScript. htmx sends the requests, and R answers with the piece of HTML that changes.
- [errors.R](errors.md): Error pages for people and JSON errors for programs. The visitor gets a number to report, and the log has the message.

## Send live updates

- [dashboard.R](dashboard.md): A dashboard that updates itself. R measures once a second, and an event channel sends the numbers to every open page.
- [chat.R](chat.md): A chat page. The browser sends messages with ordinary POST requests, and an event channel broadcasts each one to every open page.
- [websocket.R](websocket.md): Rooms over WebSockets. A message goes to everyone in the same room.
- [whiteboard.R](whiteboard.md): A shared whiteboard. Every line you draw goes over a WebSocket to R, which sends it to the other people on the board.
- [stream.R](stream.md): Two streams: a large export in chunks, and a clock with server-sent events.

## Run slow work

- [mirai.R](mirai.md): Slow work in other R processes. R answers other requests while they compute.
- [jobs.R](jobs.md): Start long jobs from a page, and watch their progress. Two R processes do the work in batches, and an event channel sends every change to every open page.

## Control who gets in

- [sign-in.R](sign-in.md): Accounts in a database. The app reads the user once, when they sign in, and keeps them in the session.
- [oidc](oidc.md): Sign in with OpenID Connect. add_oidc() does the work.
- [api-keys.R](api-keys.md): API keys. The app shows a key once and stores only its hash, so nobody can read the keys from the database.
- [rate-limit.R](rate-limit.md): Limit how often each client can call a slow route: ten requests a minute.
- [layers.R](layers.md): Layers that log requests and check a token, and CORS for a browser app on another site.

## Organize, test, and deploy an app

- [project](project.md): An app in several files, with tests and a file for deployment.

## Build with AI

- [llm-chat.R](llm-chat.md): A chat with a language model. The answer streams to the browser as the model writes it, each visitor has a conversation, and the key stays on the server.
- [llm-extract.R](llm-extract.md): An API that turns text into data with a language model.
- [llm-fake-model.R](llm-fake-model.md): A stand-in for a language model, for trying and testing an app without a key or a bill. It answers the OpenAI chat completions API: a stream of words, one answer, or data for a JSON Schema.
- [mcp.R](mcp.md): Tools for language models, next to the other routes of an app. This is an endpoint for the Model Context Protocol (MCP). It speaks the 2026-07-28 version, and 2025-11-25 for clients that begin with `initialize`.
- [mcp-mcptools.R](mcp-mcptools.md): The MCP server from the mcptools package, on doorbell. mcptools handles the protocol, and doorbell takes the place of httpuv.

## Run an app you already have

- [shiny.R](shiny.md): An ordinary Shiny app on doorbell. 'Rust' keeps the page for a minute, so only the first visitor waits for R to render it.
- [plumber2.R](plumber2.md): An ordinary plumber2 API on doorbell, with a cached route and a stream.
