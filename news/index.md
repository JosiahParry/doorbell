# Changelog

## doorbell (development version)

### Breaking changes

- Make any layer value but NULL or a response an error.
- Pass req and state to handlers, and add layers.
- Rename provide() to add_context() and let packages serve pages.
- Replace middleware with hooks, provided values and sessions.
- Rework the router API and prepare for release.

### New features

- Protect a whole router with layers in nest_router().
- Print the layers and settings of a router.
- Document an API with add_openapi().
- Start apps from a \_server.yml file.
- Print the URL and open the browser from serve().
- Add add_oidc() to sign people in with OpenID Connect.

### Improvements

- Read a session with one function.
- Skip the text checks in response() for the usual types.
- Start an app with many routes faster.
- Read the Content-Type of a request faster.
- Write session cookies a third faster.
- Skip the date check for most JSON values.

### Bug fixes

- Keep a silent provider from blocking other sign-ins.
- Find only exact names in the session.
- Keep visitors from writing lines in the log.
- Sign people in again after the provider sent broken keys.
- Refuse an ID token without a `sub`.
- Let a client finish sending a body that is too large.
- List tasks in the order of their numbers and refuse bad input in
  examples.
- Require the rlang version that has the argument checks.
- Percent-encode the URL in redirect().
- Say what to do when a port is in use.
- Explain why a route can’t be added.
- Log which route and function failed.
- Name the object that can’t be written as JSON.
- Refuse unsupported WebSocket versions and methods.
- Send valid WebSocket close codes and reasons.
- Send the whole file for ranges that can’t be honored.
- Prefer If-None-Match to If-Modified-Since for files.
- Keep serving after an error in a later() callback.
- Keep the example servers running after a failed timer.
- Answer every request that waits at the same time.
