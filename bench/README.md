# Benchmarks

`compare/` runs the same small app in doorbell, plumber, plumber2, fiery, ambiorix, and httpuv, and measures each one.
httpuv is the baseline, because the other four R packages run on it.

## Results

<!-- results -->

5 rounds on 2026-12-26, on an Apple M4 Pro with R 4.6.1, doorbell at commit `b283ce0`.
Versions: doorbell 0.1.0, httpuv 1.6.17, plumber 1.3.3, plumber2 0.2.0, fiery 1.5.0, ambiorix 3.0.0.

Requests per second, where more is better:

|  | doorbell | httpuv | plumber | plumber2 | fiery | ambiorix |
| :-- | --: | --: | --: | --: | --: | --: |
| Text | 115,520 ±1% | 21,353 ±1% | 2,683 ±0% | 2,849 ±0% | 3,766 ±0% | 4,922 ±1% |
| JSON, small list | 37,356 ±1% | 20,485 ±1% | 2,063 ±2% | 2,350 ±0% | 1,554 ±1% | 4,642 ±0% |
| JSON, `mtcars` | 24,402 ±1% | 16,443 ±1% | 1,095 ±1% | 999 ±0% | 959 ±0% | 4,501 ±0% |
| Path and query parameters | 32,284 ±1% | 17,626 ±1% | 2,116 ±0% | 2,211 ±1% | 1,560 ±0% | 3,911 ±0% |
| POST a JSON body | 24,168 ±1% | 5,071 ±2% | 1,374 ±2% | 1,225 ±1% | 1,009 ±0% | 2,362 ±1% |
| Static file, 10 KB | 142,320 ±0% | 35,283 ±1% | 1,654 ±1% | 35,540 ±0% | 35,376 ±1% | 35,270 ±1% |
| Page with a session | 7,006 ±1% |  | 1,700 ±2% | 1,805 ±0% | 2,062 ±1% |  |
| Text, 1 connection | 15,307 ±1% | 9,886 ±0% | 2,056 ±1% | 2,276 ±1% | 2,690 ±1% | 3,625 ±5% |
| Text beside slow requests | 111,800 ±0% | 20,955 ±1% | 2,502 ±1% | 2,632 ±0% | 3,604 ±1% | 4,879 ±0% |

Latency in milliseconds, median / 99th percentile:

|  | doorbell | httpuv | plumber | plumber2 | fiery | ambiorix |
| :-- | --: | --: | --: | --: | --: | --: |
| Text | 0.25 / 0.57 | 1.45 / 2.11 | 11.5 / 16.5 | 11.5 / 13.4 | 8.04 / 11.9 | 6.30 / 7.70 |
| JSON, small list | 0.77 / 2.83 | 1.52 / 2.36 | 15.4 / 19.3 | 13.1 / 17.1 | 20.7 / 23.5 | 6.55 / 9.53 |
| JSON, `mtcars` | 1.25 / 3.40 | 1.89 / 2.96 | 27.2 / 50.5 | 31.8 / 36.0 | 33.1 / 36.3 | 6.90 / 8.42 |
| Path and query parameters | 0.93 / 2.62 | 1.74 / 2.82 | 15.1 / 18.2 | 13.9 / 18.9 | 20.6 / 23.3 | 7.91 / 9.74 |
| POST a JSON body | 1.24 / 2.90 | 5.91 / 9.10 | 23.4 / 29.5 | 25.2 / 56.3 | 30.1 / 55.9 | 13.1 / 16.9 |
| Static file, 10 KB | 0.22 / 0.28 | 0.88 / 1.22 | 19.2 / 25.0 | 0.89 / 1.14 | 0.90 / 1.15 | 0.89 / 1.21 |
| Page with a session | 4.31 / 6.35 |  | 18.2 / 42.8 | 17.9 / 22.5 | 15.7 / 18.8 |  |
| Text, 1 connection | 0.06 / 0.08 | 0.10 / 0.12 | 0.46 / 1.41 | 0.41 / 1.85 | 0.34 / 1.62 | 0.25 / 0.38 |
| Text beside slow requests | 0.25 / 0.63 | 1.45 / 2.63 | 12.4 / 17.0 | 11.3 / 44.9 | 8.14 / 14.6 | 6.30 / 8.74 |

The R process:

|  | doorbell | httpuv | plumber | plumber2 | fiery | ambiorix |
| :-- | --: | --: | --: | --: | --: | --: |
| Startup, ms | 726 | 295 | 371 | 500 | 405 | 349 |
| Memory at start, MB | 138 | 90 | 120 | 160 | 130 | 101 |
| Memory after load, MB | 289 | 133 | 150 | 191 | 158 | 139 |

Some requests failed: httpuv in static_file, plumber2 in static_file, fiery in static_file, ambiorix in static_file.

<!-- /results -->

The ± is half the range over the rounds, as a percentage of the median.
The raw numbers are in [compare/results.csv](compare/results.csv).

### Where doorbell is not ahead

- doorbell uses the most memory after the load, and answers the most requests in that time.
  The memory stops growing after about one million requests, so this is not a leak.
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
- These numbers are from one computer and one operating system, so yours can differ.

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
