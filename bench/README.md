# Benchmarks

Compare the same small app in doorbell, nanonext, plumber, plumber2, fiery, ambiorix, and httpuv.
httpuv is the baseline, because plumber, plumber2, fiery, and ambiorix run on it.
The `doorbell::mask_httpuv()` column is the httpuv app, run on doorbell without changes.

## Results

<!-- results -->

5 rounds on 2027-01-01, on an Apple M4 Pro with R 4.6.1, doorbell at commit `8f02732`.
Versions: doorbell 0.1.0, httpuv 1.6.17, nanonext 1.10.2, plumber 1.3.3, plumber2 0.2.0, fiery 1.5.0, ambiorix 3.0.0.

Requests per second, where more is better:

| Request | doorbell | doorbell::mask_httpuv() | httpuv | nanonext | plumber | plumber2 | fiery | ambiorix |
| :-- | --: | --: | --: | --: | --: | --: | --: | --: |
| Text | 118,250 ±0% | 54,172 ±1% | 20,981 ±1% | 25,954 ±1% | 2,789 ±2% | 2,893 ±1% | 3,838 ±1% | 5,088 ±1% |
| JSON, small list | 87,303 ±1% | 47,369 ±1% | 20,148 ±1% | 24,540 ±1% | 2,148 ±1% | 2,412 ±1% | 1,595 ±1% | 4,773 ±1% |
| JSON, `mtcars` | 31,194 ±0% | 29,850 ±1% | 16,151 ±1% | 24,794 ±2% | 1,160 ±2% | 1,029 ±2% | 995 ±3% | 4,622 ±1% |
| Path and query parameters | 58,925 ±1% | 33,342 ±2% | 17,384 ±1% | 24,015 ±1% | 2,161 ±1% | 2,278 ±1% | 1,614 ±2% | 4,032 ±1% |
| POST a JSON body | 34,322 ±0% | 34,887 ±0% | 5,002 ±2% | 21,557 ±2% | 1,430 ±1% | 1,263 ±1% | 1,055 ±2% | 2,344 ±1% |
| Static file, 10 KB | 141,620 ±1% | 141,800 ±1% | 35,174 ±1% | 80,626 ±2% | 1,696 ±1% | 35,216 ±1% | 35,105 ±0% | 34,972 ±1% |
| Page with a session | 8,803 ±1% |  |  |  | 1,818 ±1% | 1,799 ±2% | 2,048 ±1% |  |
| Text, 1 connection | 16,673 ±1% | 13,888 ±0% | 9,901 ±0% | 17,512 ±1% | 2,115 ±0% | 2,317 ±1% | 2,703 ±2% | 4,021 ±2% |
| Text beside slow requests | 116,600 ±1% | 51,589 ±1% | 20,707 ±1% | 25,924 ±1% | 2,568 ±0% | 2,748 ±2% | 3,752 ±2% | 4,988 ±0% |

Latency in milliseconds, median / 99th percentile:

| Request | doorbell | doorbell::mask_httpuv() | httpuv | nanonext | plumber | plumber2 | fiery | ambiorix |
| :-- | --: | --: | --: | --: | --: | --: | --: | --: |
| Text | 0.25 / 0.57 | 0.56 / 1.91 | 1.47 / 2.14 | 1.24 / 1.71 | 11.0 / 15.8 | 11.2 / 12.9 | 7.90 / 11.6 | 6.09 / 7.48 |
| JSON, small list | 0.34 / 0.63 | 0.65 / 2.04 | 1.55 / 2.39 | 1.30 / 1.72 | 14.8 / 17.9 | 12.9 / 16.7 | 20.0 / 24.0 | 6.35 / 9.18 |
| JSON, `mtcars` | 0.98 / 2.58 | 1.05 / 2.46 | 1.92 / 3.05 | 1.27 / 1.63 | 25.9 / 48.6 | 30.9 / 34.6 | 31.9 / 35.0 | 6.71 / 8.25 |
| Path and query parameters | 0.51 / 1.96 | 0.90 / 2.28 | 1.76 / 2.82 | 1.32 / 1.71 | 14.7 / 19.9 | 13.5 / 18.0 | 19.9 / 22.1 | 7.68 / 9.41 |
| POST a JSON body | 0.87 / 2.23 | 0.88 / 2.19 | 5.92 / 11.9 | 1.48 / 1.94 | 22.6 / 27.5 | 24.5 / 54.5 | 28.4 / 54.1 | 13.1 / 17.8 |
| Static file, 10 KB | 0.22 / 0.28 | 0.22 / 0.28 | 0.89 / 1.18 | 0.36 / 0.96 | 18.3 / 40.2 | 0.90 / 1.14 | 0.90 / 1.13 | 0.90 / 1.18 |
| Page with a session | 3.34 / 5.31 |  |  |  | 17.4 / 22.8 | 17.7 / 22.9 | 16.0 / 19.4 |  |
| Text, 1 connection | 0.06 / 0.08 | 0.07 / 0.10 | 0.10 / 0.11 | 0.06 / 0.07 | 0.44 / 1.40 | 0.39 / 1.80 | 0.33 / 1.59 | 0.24 / 0.34 |
| Text beside slow requests | 0.25 / 0.61 | 0.58 / 2.00 | 1.48 / 2.71 | 1.24 / 1.78 | 12.0 / 17.2 | 10.4 / 42.2 | 8.02 / 12.4 | 6.12 / 8.78 |

The R process:

|  | doorbell | doorbell::mask_httpuv() | httpuv | nanonext | plumber | plumber2 | fiery | ambiorix |
| :-- | --: | --: | --: | --: | --: | --: | --: | --: |
| Startup, ms | 957 | 698 | 281 | 255 | 360 | 483 | 386 | 335 |
| Memory at start, MB | 144 | 131 | 90 | 86 | 120 | 160 | 130 | 101 |
| Memory after load, MB | 187 | 163 | 133 | 96 | 153 | 190 | 158 | 139 |

Some requests failed: httpuv in static_file, plumber2 in static_file, fiery in static_file, ambiorix in static_file.

<!-- /results -->

The ± is half the range over the rounds, as a percentage of the median.
The raw numbers are in [compare/results.csv](compare/results.csv).

### Where doorbell is not ahead

- For text over one connection, nanonext answers about 5% more requests.
- For `mtcars`, parameters, and a JSON body, the slowest 1% of requests are faster with nanonext.
  The median is lower with doorbell.
- Memory after the load is about twice as high with doorbell as with nanonext, and about the same as with plumber2.
  It is stable after about one million requests, so this is not a leak.
- Startup is slowest with doorbell.
  About 0.4 seconds and 17 MB are from `pkgload::load_all()`, which you don't need for an installed package.
- For a session or a data frame, the lead over httpuv is smaller than for text, because most of the time is spent in R code and the JSON writer.

## Run it again

You need Rust, [`oha`](https://github.com/hatoo/oha), and these R packages:
`ambiorix`, `curl`, `fiery`, `httpuv`, `mirai`, `nanonext`, `pkgload`, `plumber`, `plumber2`, `processx`, `promises`, `ps`, `reqres`, `routr`, and `yyjsonr`.

```sh
Rscript bench/compare/run.R
```

You get five rounds of about 90 seconds each, for the last commit, in `compare/results.csv`, on this page, and in the README of the package.
Close other programs first, because they change the numbers.
Port 8380 must be free.

For a quick try, run one round:

```sh
Rscript bench/compare/run.R 1
```

## Method

- Each framework uses its documented functions, one R process, and `127.0.0.1`.
  The apps are in [compare/apps](compare/apps).
- The payload of each framework is checked before each measurement.
  Numbers in JSON can differ in form, such as `21` and `21.0`.
- Each round starts each server once, and a different framework goes first.
- Requests are sent with `oha` for one second over 32 connections, after 300 requests that are not counted.
  On each connection, the next request is sent after the last answer.
- Requests send the cookies back, as a browser does, and ask for an uncompressed response.
- The slow requests are sent over four more connections, and wait 0.25 seconds in a second R process.
- The session cookie is handled on every route in plumber, because `pr_cookie()` only works on the outer router.
  Without it, plain text is about 13% faster.
- There are no sessions in httpuv, nanonext, and ambiorix, so that row is empty for them.
- There is no router or JSON writer in httpuv, so its app compares paths and calls yyjsonr.
- There are no path parameters or JSON writer in nanonext, so its app reads the path and calls yyjsonr.

## Limits

- Most handlers do more work than these.
  If yours needs 10 milliseconds, you get fewer than 100 requests per second from one R process with every framework here.
- The client and the server are on one computer, so there is no network delay.
- With 32 busy connections, the latency is mostly time in the queue.
  For the time of one request, see the row with one connection.
- JSON speed depends on the writer: yyjsonr in doorbell and ambiorix, and `jsonlite` in plumber, plumber2, and fiery.
- Static file connections are closed by httpuv after several hundred requests, and the next request fails.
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

"No" means that there is no function for it in the package.
You can often add the feature yourself, such as a filter that sets CORS headers.

### Sources

The table is for the installed versions listed under the results.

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
