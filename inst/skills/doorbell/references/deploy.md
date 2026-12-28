# Start and deploy an app

## serve()

```r
app <- router() |> route_get("/", "Hello")

serve(
  app,
  host = Sys.getenv("HOST", "127.0.0.1"),
  port = as.integer(Sys.getenv("PORT", "8080"))
)
```

- `serve()` blocks. With `block = FALSE` it returns the server. In the console it also opens the app in a browser.
  Change that with `block` and `open`, and use `open = FALSE` in tests.
- Use `port = 0` for a free port. `server$url()` is the address, and `server$stop()` stops the server.
- `HOST` and `PORT` are what [ricochet](https://ricochet.rs) sets.

## _server.yml

On a platform that supports `_server.yml`, the app starts with `launch_server()`:

```yaml
engine: doorbell
constructor: app.R
options:
  host: 0.0.0.0
  port: 8000
```

End `app.R` with a router or with `serve()`.
Don't call `launch_server()` in the app.
Try it with `Rscript -e 'doorbell::launch_server("_server.yml")'`.

## Before you deploy

- Set `DOORBELL_SESSION_KEY` if you use `add_sessions()`.
- Read secrets with `Sys.getenv()`.
- Limit uploads with `options(doorbell.max_body_bytes = 10e6)` before `serve()`.
- Variables, caches, and channels are separate in each copy of the app, so store shared data in a database.
- Behind a proxy with HTTPS, set the `X-Forwarded-Proto` header in the proxy, so that session cookies are secure.
- nginx sends events from doorbell on at once. For another proxy, you may have to turn off buffering.

`?doorbell` lists the other options.
