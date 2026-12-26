# Changelog

## doorbell (development version)

### Breaking changes

- Pass req and state to handlers, and add layers.
- Rename provide() to add_context() and let packages serve pages.
- Replace middleware with hooks, provided values and sessions.
- Rework the router API and prepare for release.

### New features

- Add add_oidc() to sign people in with OpenID Connect.

### Bug fixes

- Answer every request that waits at the same time.
