# Deploy an app

Run an app on ricochet, from a _server.yml file, in Docker, or behind a proxy.

```r
library(doorbell)

app <- router() |>
  add_sessions() |>
  route_get("/", "Hello from the server") |>
  route_get("/health", "ok")

serve(
  app,
  host = Sys.getenv("HOST", "127.0.0.1"),
  port = as.integer(Sys.getenv("PORT", "8080"))
)
```

Set the address with the environment variables `HOST` and `PORT`.
Without them, the app runs on port 8080 of your own computer.

```sh
curl localhost:8080/health
#> ok
```

## ricochet

[ricochet](https://ricochet.rs) runs R apps, restarts them after a crash, and starts more copies when many people visit.
It sets the address of the app in the environment variables `HOST` and `PORT`.

Next to `app.R`, write `_ricochet.toml`:

```toml
[content]
name = "Hello"
entrypoint = "app.R"
content_type = "r-service"

[language]
name = "r"
packages = "renv.lock"

[serve]
min_instances = 0
max_instances = 5
```

Record your packages, sign in, and deploy:

```sh
Rscript -e 'renv::snapshot()'
ricochet login -S https://try.ricochet.rs
ricochet deploy
```

See the ricochet docs for the [command line tool](https://docs.ricochet.rs/latest/user/deployment/1-ricochet-cli/) and [every setting](https://docs.ricochet.rs/latest/user/deployment/2-ricochet-toml/).
You need Rust 1.85 or later on a server that installs doorbell from source.

Set `max_instances = 1` if all clients have to use the same R process, for example to share an [event channel](streams.md).
Variables, cache, and channels are separate in each copy of an app.

## Set the session key

If you use `add_sessions()`, create a key once:

```r
create_session_key()
```

Set it as the environment variable `DOORBELL_SESSION_KEY`.
On ricochet, open the app and select the **Environment Variables** tab.
Without it, everybody is signed out when the app restarts, and the key is different in each copy of the app.

## _server.yml

On a platform that supports [`_server.yml`](https://posit-dev.github.io/plumber2/articles/hosting.html), you can start the app from a file next to `app.R`:

```yaml
engine: doorbell
constructor: app.R
options:
  host: 0.0.0.0
  port: 8000
```

End `app.R` with `serve(app)` or with the router alone.
To start the app the way a platform does, run:

```r
doorbell::launch_server("_server.yml")
```

## Docker

```dockerfile
FROM rocker/r-ver:4.6

RUN apt-get update \
  && apt-get install -y curl xz-utils libssl-dev libsodium-dev \
  && curl -fsSL https://sh.rustup.rs | sh -s -- -y --profile minimal
ENV PATH="/root/.cargo/bin:$PATH"

RUN Rscript -e 'install.packages("pak")' \
  && Rscript -e 'pak::pak("JosiahParry/doorbell")'

COPY app.R /app/app.R
WORKDIR /app
ENV HOST=0.0.0.0 PORT=8080
EXPOSE 8080
CMD ["Rscript", "app.R"]
```

```sh
docker build -t hello .
docker run --rm -p 8080:8080 -e DOORBELL_SESSION_KEY hello
```

In a container, use `host = "0.0.0.0"`.
With `"127.0.0.1"`, you can connect only from inside the container.

## HTTPS

doorbell has no HTTPS, so put a proxy in front of it.
On ricochet, that is already done.

With [Caddy](https://caddyserver.com), you write three lines, and the certificate is automatic:

```text
example.com {
  reverse_proxy 127.0.0.1:8080
}
```

With nginx, pass WebSockets on, turn off buffering so that events aren't delayed, and set the scheme:

```nginx
location / {
  proxy_pass http://127.0.0.1:8080;
  proxy_http_version 1.1;
  proxy_set_header Host $host;
  proxy_set_header X-Forwarded-Proto $scheme;
  proxy_set_header Upgrade $http_upgrade;
  proxy_set_header Connection "upgrade";
  proxy_buffering off;
}
```

doorbell marks the session cookie as HTTPS only if `X-Forwarded-Proto` is `https`.
Keep `host = "127.0.0.1"` behind a proxy on the same computer, so that nobody can go around it.

Behind a proxy, `req$remote_addr()` is the address of the proxy.

## Before you go live

- Set `DOORBELL_SESSION_KEY`.
- Set `options(doorbell.max_body_bytes = 10e6)`, or another limit that fits your uploads.
- Add a route such as `route_get("/health", "ok")` for the platform to check.
- Read secrets with `Sys.getenv()`, never from the script.
