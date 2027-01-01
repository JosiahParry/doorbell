# Examples

## Build an API

- [api.R](api.md): A JSON API for a list of tasks.
- [predict.R](predict.md): Predictions from a model as a JSON API. Fit the model once, when you start the app, and check every request before you predict.
- [duckdb.R](duckdb.md): Query a Parquet file with DuckDB, and send the rows as JSON, CSV, or Arrow.
- [proxy.R](proxy.md): Call another API without blocking R, and cache each answer for ten minutes.
- [webhook.R](webhook.md): Receive a webhook. Each body is signed with a shared secret, as on GitHub. Use a layer to reject a body with a wrong signature.

## Build a web page

- [crud.R](crud.md): List, add, edit, and delete rows of a SQLite table, with a page and a form.
- [upload.R](upload.md): Upload a CSV file and see what is in it, and download a data frame as CSV.
- [plot.R](plot.md): A ggplot2 plot as PNG or SVG. Draw each plot once, and send it from memory for the next five minutes.
- [htmx.R](htmx.md): Search as you type and change one row, without writing JavaScript. Send back only the piece of HTML that changes.
- [errors.R](errors.md): Error pages for people and JSON errors for programs. Visitors get a number to report, and you find the message under that number in the log.

## Send live updates

- [dashboard.R](dashboard.md): A live dashboard. Measure once a second, and send the numbers to every open page with an event channel.
- [chat.R](chat.md): A chat page. Send messages with ordinary POST requests, and broadcast each one to every open page with an event channel.
- [websocket.R](websocket.md): Rooms over WebSockets. Send a message to everyone in the same room.
- [whiteboard.R](whiteboard.md): A shared whiteboard. Draw a line, and send it over a WebSocket to the other people on the board.
- [stream.R](stream.md): Two streams: a large export in chunks, and a clock with server-sent events.

## Run slow work

- [mirai.R](mirai.md): Slow work in other R processes, without blocking other requests.
- [jobs.R](jobs.md): Start long jobs from a page, and watch their progress. Work in batches in two R processes, and send every change to every open page with an event channel.

## Control who gets in

- [sign-in.R](sign-in.md): Accounts in a database. You look the user up once, when they sign in, and store them in the session.
- [oidc](oidc.md): Sign in with OpenID Connect, with add_oidc().
- [api-keys.R](api-keys.md): API keys. You see a key once. Only its hash is stored, so nobody can read the keys from the database.
- [rate-limit.R](rate-limit.md): Limit how often each client can call a slow route: ten requests a minute.
- [layers.R](layers.md): Layers that log requests and check a token, and CORS for a browser app on another site.

## Organize, test, and deploy an app

- [project](project.md): An app in several files, with tests and a file for deployment.

## Build with AI

- [llm-chat.R](llm-chat.md): A chat with a language model. Stream the answer to the browser, with a separate conversation for each visitor, and keep the key on the server.
- [llm-extract.R](llm-extract.md): An API that turns text into data with a language model.
- [llm-fake-model.R](llm-fake-model.md): A stand-in for a language model, to try and test an app without a key or a bill. Use it like the OpenAI chat completions API, for a stream of words, one answer, or data for a JSON Schema.
- [mcp.R](mcp.md): Tools for language models, next to the other routes of an app. Each route with `@tool` in the comment above it is also a tool at /mcp, an endpoint for the Model Context Protocol (MCP).
- [mcp-mcptools.R](mcp-mcptools.md): The MCP server from the mcptools package, on doorbell instead of httpuv.

## Run an app you already have

- [shiny.R](shiny.md): An ordinary Shiny app on doorbell, with the page cached for a minute.
- [plumber2.R](plumber2.md): An ordinary plumber2 API on doorbell, with a cached route and a stream.
