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

- In a script `serve()` blocks. In the console it returns the server, and opens the app in a browser.
  `block` and `open` change that, and `open = FALSE` suits tests.
- `port = 0` takes a free port. `server$url()` has the address, and `server$stop()` ends it.
- `HOST` and `PORT` are what [ricochet](https://ricochet.rs) sets.

## _server.yml

A platform that supports `_server.yml` starts the app with `launch_server()`:

```yaml
engine: doorbell
constructor: app.R
options:
  host: 0.0.0.0
  port: 8000
```

`app.R` ends with a router or with `serve()`.
Don't call `launch_server()` in the app.
Try it with `Rscript -e 'doorbell::launch_server("_server.yml")'`.

## Before you deploy

- Set `DOORBELL_SESSION_KEY` if the app uses `add_sessions()`.
- Read secrets with `Sys.getenv()`.
- Limit uploads with `options(doorbell.max_body_bytes = 10e6)` before `serve()`.
- Variables, caches, and channels belong to one R process.
  Several copies of the app don't share them, so keep shared data in a database.
- Behind a proxy that ends HTTPS, session cookies are secure if the proxy sends `X-Forwarded-Proto`.
- doorbell tells nginx to pass events on at once. Another proxy may need a setting for streams.

`?doorbell` lists the other options.
