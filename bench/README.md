# Benchmarks

`compare/` runs the same small app in doorbell, plumber, plumber2, fiery, ambiorix, and httpuv, and measures each one.
httpuv is the baseline, because the other four R packages run on it.

## Results

<!-- results -->

5 rounds on 2026-12-26, on an Apple M4 Pro with R 4.6.1, doorbell at commit `6296195`.
Versions: doorbell 0.1.0, httpuv 1.6.17, plumber 1.3.3, plumber2 0.2.0, fiery 1.5.0, ambiorix 3.0.0.

Requests per second, where more is better:

|  | doorbell | httpuv | plumber | plumber2 | fiery | ambiorix |
| :-- | --: | --: | --: | --: | --: | --: |
| Text | 114,730 ±1% | 21,258 ±2% | 2,658 ±2% | 2,782 ±2% | 3,737 ±3% | 4,894 ±0% |
| JSON, small list | 37,425 ±0% | 20,330 ±2% | 2,065 ±4% | 2,333 ±2% | 1,544 ±4% | 4,627 ±0% |
| JSON, `mtcars` | 24,334 ±2% | 16,334 ±1% | 1,064 ±4% | 993 ±0% | 957 ±3% | 4,467 ±1% |
| Path and query parameters | 32,270 ±1% | 17,673 ±4% | 2,082 ±4% | 2,193 ±1% | 1,558 ±3% | 3,884 ±0% |
| POST a JSON body | 24,089 ±1% | 5,108 ±4% | 1,342 ±5% | 1,178 ±4% | 989 ±8% | 2,346 ±1% |
| Static file, 10 KB | 142,380 ±1% | 35,982 ±3% | 1,643 ±5% | 37,008 ±1% | 36,948 ±4% | 35,758 ±1% |
| Page with a session | 4,914 ±3% |  | 1,664 ±8% | 1,797 ±3% | 2,061 ±3% |  |
| Text, 1 connection | 15,441 ±2% | 9,866 ±2% | 1,997 ±4% | 2,226 ±1% | 2,648 ±0% | 3,522 ±3% |
| Text beside slow requests | 110,030 ±0% | 20,803 ±2% | 2,456 ±2% | 2,566 ±3% | 3,585 ±2% | 4,840 ±1% |

Latency in milliseconds, median / 99th percentile:

|  | doorbell | httpuv | plumber | plumber2 | fiery | ambiorix |
| :-- | --: | --: | --: | --: | --: | --: |
| Text | 0.25 / 0.57 | 1.45 / 2.20 | 11.6 / 16.5 | 11.7 / 14.2 | 8.10 / 12.0 | 6.33 / 8.10 |
| JSON, small list | 0.77 / 2.81 | 1.53 / 2.39 | 15.4 / 18.6 | 13.2 / 17.1 | 20.8 / 24.0 | 6.54 / 9.53 |
| JSON, `mtcars` | 1.25 / 3.42 | 1.90 / 2.98 | 28.1 / 53.2 | 32.0 / 35.9 | 33.2 / 36.5 | 6.94 / 8.51 |
| Path and query parameters | 0.93 / 2.61 | 1.74 / 2.78 | 15.2 / 19.3 | 14.1 / 19.2 | 20.5 / 23.3 | 7.95 / 9.80 |
| POST a JSON body | 1.24 / 2.88 | 5.84 / 11.6 | 23.6 / 32.3 | 25.4 / 57.0 | 32.0 / 57.4 | 13.1 / 17.8 |
| Static file, 10 KB | 0.22 / 0.28 | 0.87 / 1.19 | 19.3 / 25.0 | 0.85 / 1.14 | 0.85 / 1.16 | 0.88 / 1.19 |
| Page with a session | 6.10 / 8.67 |  | 18.3 / 45.4 | 17.9 / 22.7 | 15.7 / 19.2 |  |
| Text, 1 connection | 0.06 / 0.08 | 0.10 / 0.12 | 0.47 / 1.43 | 0.41 / 1.88 | 0.35 / 1.62 | 0.26 / 0.37 |
| Text beside slow requests | 0.26 / 0.66 | 1.47 / 2.67 | 12.5 / 18.3 | 11.6 / 44.7 | 8.18 / 14.6 | 6.34 / 8.92 |

The R process:

|  | doorbell | httpuv | plumber | plumber2 | fiery | ambiorix |
| :-- | --: | --: | --: | --: | --: | --: |
| Startup, ms | 752 | 294 | 371 | 526 | 409 | 351 |
| Memory at start, MB | 139 | 90 | 120 | 160 | 130 | 101 |
| Memory after load, MB | 289 | 133 | 151 | 190 | 157 | 139 |

Some requests failed: httpuv in static_file, plumber2 in static_file, fiery in static_file, ambiorix in static_file.

<!-- /results -->

The ± is half the range over the rounds, as a percentage of the median.
The raw numbers are in [compare/results.csv](compare/results.csv).

### Where doorbell is not ahead

- doorbell uses the most memory after the load.
  It also answers the most requests in that time.
- With JSON from a function, httpuv's slowest 1% of requests are a little faster than doorbell's.
  The median is still lower with doorbell.
- doorbell is the slowest to start here.
  `pkgload::load_all()` adds about 0.4 seconds and 17 MB, which an installed package doesn't need.
- When a handler sends a session or a data frame, R code and the JSON writer need most of the time, so the lead over httpuv is smaller than for text.

## Run it again

You need Rust, [`oha`](https://github.com/hatoo/oha), and these R packages:
`ambiorix`, `curl`, `fiery`, `httpuv`, `mirai`, `pkgload`, `plumber`, `plumber2`, `processx`, `ps`, `reqres`, `routr`, and `yyjsonr`.

```sh
Rscript bench/compare/run.R
```

The command builds the last commit with optimizations, runs five rounds of about 65 seconds each, and writes the results to `compare/results.csv` and this page.
Close other programs first, because they change the numbers.
Port 8380 must be free.

To try it quickly, ask for one round:

```sh
Rscript bench/compare/run.R 1
```

## Method

- Each framework uses its documented functions, one R process, and `127.0.0.1`.
  The apps are in [compare/apps](compare/apps).
- Before each measurement the script checks that the framework sends the expected payload.
  Numbers in JSON can differ in form, such as `21` and `21.0`.
- Each round starts each server once, and a different framework goes first.
- `oha` sends requests for one second over 32 connections, after 300 requests that are not counted.
  It waits for an answer before it sends the next request on a connection.
- Requests send the cookies back, as a browser does, and ask for an uncompressed response.
- The slow requests come from four more connections and wait 0.25 seconds in a second R process.
- plumber handles the session cookie on every route, because `pr_cookie()` only works on the outer router.
  Without it, plain text is about 13% faster.
- httpuv and ambiorix have no sessions, so that row is empty for them.
- httpuv has no router and no JSON writer.
  Its app compares paths and calls yyjsonr.

## What the numbers don't show

- Most handlers do more work than these.
  If yours needs 10 milliseconds, every framework here answers fewer than 100 requests per second in one R process.
- The client and the server share one computer, so there is no network delay.
- With 32 connections that never rest, the latency is mostly time in the queue.
  The row with one connection shows the time for one request.
- JSON speed depends on the writer.
  doorbell and ambiorix use yyjsonr, and plumber, plumber2, and fiery use `jsonlite`.
- httpuv closes a static file connection after several hundred requests, and the request on its way then fails.
  This also affects the frameworks that serve files with it.
- One computer and one operating system can't speak for others.

## Features

| | doorbell | httpuv | plumber | plumber2 | fiery | ambiorix |
| :-- | :-- | :-- | :-- | :-- | :-- | :-- |
| Router | yes | no | yes | yes | with `routr` | yes |
| Code before a handler | `layers` | no | filters | headers and routes | routes and events | `use()` |
| Sessions in a cookie | yes | no | yes | yes | yes | no |
| OpenID Connect | `add_oidc()` | no | no | with `fireproof` | with `fireproof` | no |
| WebSockets | yes | yes | no | yes | yes | yes |
| Server-sent events | yes | no | no | no | no | no |
| Promises | yes | yes | yes | yes | yes | yes |
| OpenAPI | `add_openapi()` | no | yes | yes | with `routr` | no |
| Static files without R | yes | yes | no | `api_statics()` | `serve_static()` | yes |
| Compression | yes | yes | yes | yes | yes | yes |
| CORS | `allow_cors()` | no | no | yes | with `firesafety` | no |
| `_server.yml` | yes | no | no | yes | no | no |
| Response cache | yes | no | no | no | no | no |
| Direct dependencies | 7 | 4 | 13 | 22 | 14 | 9 |
| All dependencies | 12 | 10 | 19 | 77 | 27 | 20 |
| Size with dependencies | 25 MB | 18 MB | 71 MB | 225 MB | 73 MB | 31 MB |
| Needs Rust to compile | yes | no | no | no | no | no |

"No" means that the package has no function for it.
Your own code can often add the feature, such as a filter that sets CORS headers.

### Sources

The table describes the installed versions listed under the results.

- Dependencies count the `Depends` and `Imports` packages that don't come with R.
  Sizes are of the installed directories on macOS.
- Compression: each app got a request with `Accept-Encoding: gzip`, and each answered with gzip.
- plumber: the package index, with `pr_filter()`, `pr_cookie()`, `pr_set_api_spec()`, and `pr_static()`.
  The code has no WebSocket callback.
- plumber2: `api_session_cookie()`, `api_auth_guard()`, `api_message()`, `api_statics()`, `api_security_cors()`, and the `server_yml` vignette.
- fiery: `Fire$session_cookie_settings`, `Fire$serve_static()`, and the message events.
  `guard_oidc()` is in `fireproof`, `CORS` in `firesafety`, and `openapi_route()` in `routr`.
- ambiorix: the methods of `Ambiorix` and `Router`, and the package index.
- httpuv: `startServer()` and `staticPath()`.
- Server-sent events: no code in httpuv, plumber, plumber2, fiery, `reqres`, `routr`, or ambiorix contains `event-stream`.

## Other scripts

- `run.sh` compares httpuv, the same app on doorbell, and the doorbell router.
  Set `IMPLS="httpuv doorbell router"` for all three.
- `stress.sh` sends 1,000 connections, large uploads, events, and a million requests to one server.
- `plumber2.R`, `fiery.R`, `ambiorix.R`, and `shiny.R` run an app on httpuv or, after a `mask_` function, on doorbell.
- `ws-server.R` and `ws-client.R` measure WebSocket round trips.
- `server.R` and `fiery.R` write an R profile to the file in `DOORBELL_PROF`, and `profile.R` prints it.
