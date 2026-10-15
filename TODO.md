# TODO

## extendr

Findings from building httprs that would help every extendr package.

### Safe input handlers (wake R from a file descriptor)

When R is idle at the prompt it blocks in `select()` on stdin plus any file
descriptors registered with `addInputHandler()` (`R_ext/eventloop.h`). When a
registered descriptor becomes readable, R calls the handler on its main
thread. This is how later itself wakes R.

httprs needs to wake R when a request arrives while the console is idle.
Today that goes through `later::later_fd()`: httprs's doorbell socket wakes
later's polling thread, which writes to later's own pipe, which wakes R. An
input handler would let R watch the doorbell directly: one hop instead of
two, no polling thread, and no need for a private later loop to keep
`later::loop_empty()` honest. The idle path's median latency is about 20 µs
above the `service()` path today; most of that should go away.

Using it now means hand-written `extern "C"` declarations and manual handler
lifetimes. A small safe API in extendr would make it a one-liner, e.g.

```rust
let handle = extendr_api::eventloop::on_readable(fd, || {
    // runs on R's main thread
});
// dropping `handle` calls removeInputHandler()
```

Useful for any extendr package with background work: async database
drivers, file watchers, Rust tasks reporting results to R.

Caveats:

- Unix only. Windows has no descriptor-based equivalent; later's mechanism
  stays the fallback there.
- Fires only when R is idle or processing events, as with later.
- Check where `addInputHandler()` falls on R's API / non-API lists before
  relying on it.

### Generated `$` method copies a closure on every call

The wrapper extendr generates for `#[extendr] impl` types,

```r
`$.Type` <- function(self, name) {
  func <- Type[[name]]
  environment(func) <- environment()
  func
}
```

copies the method closure and sets its environment on every `obj$method()`
call. In a hot path (httprs calls request methods several times per request)
that is measurable. Caching bound methods per object, or another dispatch
scheme, would speed up every extendr class.

### Per-object protection goes through a global mutex

Every `Robj` created is protected through `single_threaded` and the ownership
`HashMap`. Building a list of ~20 strings costs ~20 mutex and hash
operations. An API for short-lived objects created inside one `.Call` (a
protect-stack style scope) would avoid the global table.

### Symbol-only wrapper lookup

<https://github.com/extendr/extendr/pull/1009>. Generated wrappers already
call `.Call(wrap__fn, ...)` with symbols; forcing symbol-only registration
rules out the slower string lookup and `dlsym` fallback.

## httprs

- Cache the gzipped variant of cached responses, so gzip-accepting clients
  don't re-compress a cached body on every request.
- Benchmark harness: repeated runs with medians instead of single runs.
- Windows pipe servers (`startPipeServer()`).
- CRAN readiness: vendor crates, man pages, `R CMD check`.
- `test-frame-completion.R` ("a close message with no payload is processed")
  is flaky under full-suite load: it allows one `later::run_now(0.5)` for the
  WebSocket close to reach R, and the `later_fd()` doorbell's extra thread hop
  sometimes misses that window. Input handlers (above) would fix the cause.
- `print.staticPath` and friends are defined by both httprs and httpuv, so
  loading both prints "S3 methods overwritten". Consider not registering them.
- Stress test findings to investigate (`bench/stress.sh`):
  - About 24% of requests fail when every request opens a new connection
    (64 at a time). Suspects: client ephemeral ports, macOS listen backlog
    of 128 (`kern.ipc.somaxconn`).
  - The 1M-request soak had 98.1% success; find what the ~19k failures were.
  - SSE fan-out test: the POST /publish requests failed, so no events
    reached the 500 subscribers.
  - Memory stays near 1 GB after 50 MB uploads; check whether it is the
    allocator keeping freed memory or a leak.
  - The script's `wait` after killing subscribers also waits on the server
    and hangs.
