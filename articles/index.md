# Guides

## Write an app

- [Get started](get-started.md): Write an app, run it, and send it requests.
- [Routing and requests](routing.md): Match paths and read what the client sent.
- [Responses and errors](responses.md): Set the status, the headers, and the format, and send your own error responses.
- [Layers and state](layers-and-state.md): Check requests before a handler runs, and pass a database connection to handlers.
- [Sessions and sign-in](sessions.md): Remember visitors in an encrypted cookie, with your own accounts or an identity provider.
- [Static files](static-files.md): Serve a website, images, and downloads without using R.
- [API documentation](api-documentation.md): Publish a page and an OpenAPI document that describe your routes.

## Send live data

- [Streams and event channels](streams.md): Send events to browsers as they happen, and send or receive large files in parts.
- [WebSockets](websockets.md): Keep a connection open and send messages both ways.

## Keep it fast

- [Async work](async.md): Respond to other requests while you fit a model, query a database, or call another API.
- [Caching and speed](caching.md): Answer without R where you can, and measure before you change more.

## Test and deploy

- [Test an app](testing.md): Test handlers as functions, then test the whole app with real requests.
- [Deploy an app](deploy.md): Run an app on ricochet, from a _server.yml file, in Docker, or behind a proxy.

## Coming from other packages

- [Run other frameworks](other-frameworks.md): Run a Shiny, plumber2, fiery, or ambiorix app on doorbell without changing it.
- [Coming from plumber](from-plumber.md): The same API in plumber, plumber2, and doorbell, and what works differently.
