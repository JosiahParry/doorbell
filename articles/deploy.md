# Deploy an app

``` r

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

This `app.R` listens where the platform tells it to, and on port 8080 on
your computer.

``` sh
curl localhost:8080/health
#> ok
```

## ricochet

[ricochet](https://ricochet.rs) runs R apps, restarts them after a
crash, and starts more copies when many people visit. It gives an app
its address in the `HOST` and `PORT` environment variables.

Next to `app.R`, write `_ricochet.toml`:

``` toml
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

``` sh
Rscript -e 'renv::snapshot()'
ricochet login -S https://try.ricochet.rs
ricochet deploy
```

The ricochet docs explain the [command line
tool](https://docs.ricochet.rs/latest/user/deployment/1-ricochet-cli/)
and [every
setting](https://docs.ricochet.rs/latest/user/deployment/2-ricochet-toml/).
doorbell contains Rust code, so a server that installs it from source
needs Rust 1.85 or later.

Set `max_instances = 1` if clients need the same R process, for example
to share an [event
channel](https://josiahparry.github.io/doorbell/articles/streams.md).
Each copy of an app has its own variables, cache, and channels.

## Set the session key

If the app uses
[`add_sessions()`](https://josiahparry.github.io/doorbell/reference/add_sessions.md),
create a key once:

``` r

create_session_key()
```

Set it as the environment variable `DOORBELL_SESSION_KEY`. On ricochet,
open the app and select the **Environment Variables** tab. Without it, a
restart signs everybody out, and each copy of the app has its own key.

## \_server.yml

Platforms that support
[`_server.yml`](https://posit-dev.github.io/plumber2/articles/hosting.html)
can start the app from a file next to `app.R`:

``` yaml
engine: doorbell
constructor: app.R
options:
  host: 0.0.0.0
  port: 8000
```

`app.R` can end with `serve(app)` or with the router alone. To start the
app the way a platform does, run:

``` r

doorbell::launch_server("_server.yml")
```

## Docker

``` dockerfile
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

``` sh
docker build -t hello .
docker run --rm -p 8080:8080 -e DOORBELL_SESSION_KEY hello
```

A container needs `host = "0.0.0.0"`. With `"127.0.0.1"`, doorbell
accepts only connections from inside it.

## HTTPS

doorbell speaks HTTP. Put a proxy in front of it for HTTPS. ricochet has
one already.

[Caddy](https://caddyserver.com) needs three lines, and gets the
certificate for you:

``` text
example.com {
  reverse_proxy 127.0.0.1:8080
}
```

With nginx, pass WebSockets on, turn off buffering so that events arrive
at once, and name the scheme:

``` nginx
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

doorbell reads `X-Forwarded-Proto` to mark the session cookie as HTTPS
only. Keep `host = "127.0.0.1"` behind a proxy on the same computer, so
that nobody can go around it.

Behind a proxy, `req$remote_addr()` is the address of the proxy.

## Before you go live

- Set `DOORBELL_SESSION_KEY`.
- Set `options(doorbell.max_body_bytes = 10e6)`, or another limit that
  fits your uploads.
- Add a route such as `route_get("/health", "ok")` for the platform to
  check.
- Read secrets with
  [`Sys.getenv()`](https://rdrr.io/r/base/Sys.getenv.html), never from
  the script.
