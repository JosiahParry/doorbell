# Benchmarks

How fast doorbell is compared with httpuv, how the numbers were
measured, and how to reproduce them.

## Setup

All numbers come from one Apple Silicon laptop, with the load generator
on the same machine. Each server ran in its own R process. Unless noted,
[oha](https://github.com/hatoo/oha) sent requests over 32 keep-alive
connections, and each figure is requests per second.

httpuv was measured in its faster mode, with R spinning the later loop.
doorbell was measured in
[`service()`](https://josiahparry.github.io/doorbell/reference/service.md),
which is how
[`runServer()`](https://josiahparry.github.io/doorbell/reference/runServer.md),
Shiny and fiery drive it. Treat differences under about 10% as noise.

The columns compare three ways of serving the same app:

- **httpuv**: the app on httpuv.
- **drop-in**: the same httpuv-style app, unchanged, on doorbell’s
  [`startServer()`](https://josiahparry.github.io/doorbell/reference/startServer.md).
- **router**: the app rewritten with
  [`router()`](https://josiahparry.github.io/doorbell/reference/router.md),
  where routing happens in Rust and only matched handlers run in R.

## Throughput

| Workload                     | httpuv | drop-in |  router |
|:-----------------------------|-------:|--------:|--------:|
| Text response from R         | 35,700 |  57,000 |  82,900 |
| Read a header                | 35,000 |  53,900 |  71,900 |
| 10 KB response               | 30,100 |  48,900 |  77,900 |
| 10 KB upload                 |  5,600 |  24,300 |  67,400 |
| 45 KB JSON built per request |  5,400 |  11,500 |  11,600 |
| Static file                  | 31,100 | 182,400 | 182,800 |
| Fixed response or cache hit  |        |         | 183,800 |

Uploads gain the most, because doorbell reads the whole body on a Rust
thread before handing the request to R. Static files, fixed responses
and cache hits never reach R, so they run at the speed of the Rust
server. The JSON row is limited by building the JSON in R, so the router
can’t help there.

## Latency

Median latency over a single connection:

|                | httpuv | drop-in | router |
|:---------------|-------:|--------:|-------:|
| Median latency | 107 µs |   60 µs |  54 µs |

## Frameworks

Existing apps, unchanged, with one `mask_*()` call to move them onto
doorbell. The last column adds caching in Rust:
[`api_cache()`](https://josiahparry.github.io/doorbell/reference/api_cache.md)
or `@cache` for plumber2, `mask_shiny(cache_page = )` for Shiny.

| App                            | httpuv | doorbell | With Rust caching |
|:-------------------------------|-------:|---------:|------------------:|
| Shiny UI page                  |    208 |      271 |            41,700 |
| plumber2 JSON endpoint (45 KB) |    833 |      870 |            37,700 |
| fiery hello world              |  4,160 |    5,650 |                   |
| ambiorix hello world           |  6,020 |    7,050 |                   |

Uncached, these apps spend most of their time in R, in the framework’s
routing and the app’s own code, so a faster server helps less. Caching
removes R from repeated requests entirely.

For responses over about 40 KB, oha’s results depend on how the server
frames the body, so the Shiny and plumber2 rows use curl instead:
thousands of requests, 32 in parallel. The cached rates are probably
limited by curl rather than the server.

## WebSockets

An R client sent messages one after another to an echo server and timed
each round trip:

| Message size                | httpuv | doorbell |
|:----------------------------|-------:|---------:|
| 64 bytes, median round trip |  81 µs |    81 µs |
| 100 KB, median round trip   | 564 µs |   472 µs |

Small messages are limited by the R client and by R running the
callback, so the servers tie. Larger messages gain from framing on Rust
threads.

## Under load

| Scenario                                  | Result                       |
|:------------------------------------------|:-----------------------------|
| 1,000 concurrent connections, R handler   | 100% success, 73,500 req/s   |
| 1,000 concurrent connections, fixed route | 100% success, 188,500 req/s  |
| One million requests, 64 connections      | 100% success, 69,000 req/s   |
| 50 MB uploads, 4 at a time                | 100% success                 |
| Broadcast to 500 subscribers, 200 events  | all 100,000 events delivered |

Memory stayed flat across these runs.

## Reproducing

The scripts are in the `bench/` directory of the [GitHub
repository](https://github.com/JosiahParry/doorbell/tree/main/bench).
They are not installed with the package. They need
[oha](https://github.com/hatoo/oha) (`cargo install oha`) and curl, and
are run from the repository root.

``` sh
# Throughput and latency, httpuv vs doorbell
sh bench/run.sh

# Medians of 3 runs, router app included
RUNS=3 IMPLS="httpuv doorbell router" sh bench/run.sh

# Load tests
sh bench/stress.sh
```

Each framework has its own app, started on either server:

``` sh
Rscript bench/shiny.R doorbell 8080    # or httpuv
Rscript bench/plumber2.R doorbell 8080
Rscript bench/fiery.R doorbell 8080
Rscript bench/ambiorix.R doorbell 8080
```

For WebSockets, start the echo server and then the client:

``` sh
Rscript bench/ws-server.R doorbell 8080
Rscript bench/ws-client.R 8080 5000 64
```

When you run the load tests, mind the client. A test that opens a new
connection for every request runs macOS out of local ports after about
16,000 requests, and tests run right after it then fail for reasons that
have nothing to do with the server.
