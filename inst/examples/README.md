# Examples

Each file is a complete app.
The comment at the top of it says how to run it, what to try, and which packages it needs.
To run one:

```r
source(system.file("examples/crud.R", package = "doorbell"))
```

A folder has an `app.R` and the files it needs.
The examples need R 4.4 or later.

## Build an API

| Example | What it shows |
| :-- | :-- |
| [api.R](api.R) | A JSON API that lists, adds, changes, and deletes tasks |
| [predict.R](predict.R) | Predictions from a model, with checks on the input |
| [duckdb.R](duckdb.R) | Queries on a Parquet file, with JSON, CSV, or Arrow output |
| [proxy.R](proxy.R) | Calls to another API that don't block R, with cached answers |
| [webhook.R](webhook.R) | A webhook that checks the signature of the sender |

## Build a web page

| Example | What it shows |
| :-- | :-- |
| [crud.R](crud.R) | Pages and forms that change a SQLite table |
| [upload.R](upload.R) | A CSV file that somebody uploads, and a data frame to download |
| [plot.R](plot.R) | A ggplot2 plot as PNG or SVG, with a cache |
| [htmx.R](htmx.R) | Search as you type with htmx, and no JavaScript of your own |
| [errors.R](errors.R) | Error pages for people and JSON errors for programs |

## Send live updates

| Example | What it shows |
| :-- | :-- |
| [dashboard.R](dashboard.R) | Numbers and charts that change every second |
| [chat.R](chat.R) | A chat page with an event channel |
| [websocket.R](websocket.R) | Rooms over WebSockets |
| [whiteboard.R](whiteboard.R) | A whiteboard where people draw together over WebSockets |
| [stream.R](stream.R) | A large export in chunks, and a clock |

## Run slow work

| Example | What it shows |
| :-- | :-- |
| [mirai.R](mirai.R) | A slow computation in another process, while R answers others |
| [jobs.R](jobs.R) | A job queue with progress bars |

## Control who gets in

| Example | What it shows |
| :-- | :-- |
| [sign-in.R](sign-in.R) | Accounts in a database, with passwords and sessions |
| [oidc](oidc/app.R) | Sign in with OpenID Connect |
| [api-keys.R](api-keys.R) | API keys that the database stores as hashes |
| [rate-limit.R](rate-limit.R) | A limit on how often each client can call a route |
| [layers.R](layers.R) | A log, a token, and cross-origin requests |

## Organize, test, and deploy an app

| Example | What it shows |
| :-- | :-- |
| [project](project/app.R) | An app in several files, with tests and a `_server.yml` file |

## Build with AI

| Example | What it shows |
| :-- | :-- |
| [llm-chat.R](llm-chat.R) | A chat with a language model that streams its answers |
| [llm-extract.R](llm-extract.R) | An API that turns text into data with a language model |
| [llm-fake-model.R](llm-fake-model.R) | A stand-in for a language model, to test without a key |
| [mcp.R](mcp.R) | Tools for language models, behind a token and next to other routes |
| [mcp-mcptools.R](mcp-mcptools.R) | The MCP server from the mcptools package |

## Run an app you already have

| Example | What it shows |
| :-- | :-- |
| [shiny.R](shiny.R) | A Shiny app |
| [plumber2.R](plumber2.R) | A plumber2 API |
