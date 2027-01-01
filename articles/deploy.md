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
Without them, open the app on port 8080 of your own computer.

```sh
curl localhost:8080/health
#> ok
```

## ricochet

Use [ricochet](https://ricochet.rs) to run R apps, restart them after a crash, and start more copies when many people visit.
`HOST` and `PORT` are set for you.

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
To install doorbell from source, you need Rust 1.85 or later on the server.

Set `max_instances = 1` if all clients have to use the same R process, for example for an [event channel](streams.md).
Variables, caches, and channels are separate in each copy of an app.

## Set the session key

If you use `add_sessions()`, create a key once:

```r
create_session_key()
```

Set it as the environment variable `DOORBELL_SESSION_KEY`.
On ricochet, open the app and select the **Environment Variables** tab.

Without the key, everybody is signed out when you restart the app.
Use the same key for every copy of the app.

## _server.yml

On a platform that supports [`_server.yml`](https://posit-dev.github.io/plumber2/articles/hosting.html), write one next to `app.R`:

```yaml
engine: doorbell
constructor: app.R
options:
  host: 0.0.0.0
  port: 8000
```

End `app.R` with `serve(app)` or with the router alone.
To try the file, run:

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

Use `host = "0.0.0.0"` in a container.
With `"127.0.0.1"`, you can connect only from inside it.

## HTTPS

For HTTPS, put a proxy in front of the app.
On ricochet, you already have one.

With [Caddy](https://caddyserver.com), you also get a certificate:

```text
example.com {
  reverse_proxy 127.0.0.1:8080
}
```

With nginx, pass on WebSockets, turn off buffering to send events without delay, and set the scheme:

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

Set `X-Forwarded-Proto` to `https`, or the session cookie isn't limited to HTTPS.
Keep `host = "127.0.0.1"` behind a proxy on the same computer, so that nobody can connect without the proxy.

Behind a proxy, `req$remote_addr()` is the address of the proxy.

## Before you go live

- Set `DOORBELL_SESSION_KEY`.
- Set `options(doorbell.max_body_bytes = 10e6)`, or another limit that fits your uploads.
- Add a route such as `route_get("/health", "ok")` for the platform to check.
- Read secrets with `Sys.getenv()`, never from the script.
