# TODO

## extendr

Findings from building doorbell that would help every extendr package.

### Safe input handlers (wake R from a file descriptor)

When R is idle at the prompt it blocks in `select()` on stdin plus any
file descriptors registered with `addInputHandler()`
(`R_ext/eventloop.h`). When a registered descriptor becomes readable, R
calls the handler on its main thread. This is how later itself wakes R.

doorbell needs to wake R when a request arrives while the console is
idle. Today that goes through
[`later::later_fd()`](https://later.r-lib.org/reference/later_fd.html):
doorbell’s doorbell socket wakes later’s polling thread, which writes to
later’s own pipe, which wakes R. An input handler would let R watch the
doorbell directly: one hop instead of two, no polling thread, and no
need for a private later loop to keep
[`later::loop_empty()`](https://later.r-lib.org/reference/loop_empty.html)
honest. The idle path’s median latency is about 20 µs above the
[`service()`](https://josiahparry.github.io/doorbell/reference/service.md)
path today; most of that should go away.

Using it now means hand-written `extern "C"` declarations and manual
handler lifetimes. A small safe API in extendr would make it a
one-liner, e.g.

``` rust
let handle = extendr_api::eventloop::on_readable(fd, || {
    // runs on R's main thread
});
// dropping `handle` calls removeInputHandler()
```

Useful for any extendr package with background work: async database
drivers, file watchers, Rust tasks reporting results to R.

Caveats:

- Unix only. Windows has no descriptor-based equivalent; later’s
  mechanism stays the fallback there.
- Fires only when R is idle or processing events, as with later.
- Check where `addInputHandler()` falls on R’s API / non-API lists
  before relying on it.

### Generated `$` method copies a closure on every call

The wrapper extendr generates for `#[extendr] impl` types,

``` r

`$.Type` <- function(self, name) {
  func <- Type[[name]]
  environment(func) <- environment()
  func
}
```

copies the method closure and sets its environment on every
`obj$method()` call. In a hot path (doorbell calls request methods
several times per request) that is measurable. Caching bound methods per
object, or another dispatch scheme, would speed up every extendr class.

### Per-object protection goes through a global mutex

Every `Robj` created is protected through `single_threaded` and the
ownership `HashMap`. Building a list of ~20 strings costs ~20 mutex and
hash operations. An API for short-lived objects created inside one
`.Call` (a protect-stack style scope) would avoid the global table.

### Symbol-only wrapper lookup

<https://github.com/extendr/extendr/pull/1009>. Generated wrappers
already call `.Call(wrap__fn, ...)` with symbols; forcing symbol-only
registration rules out the slower string lookup and `dlsym` fallback.

## doorbell

- CRAN readiness: vendor the crates (`rextendr::vendor_pkgs()`) and
  depend on an extendr release from crates.io instead of git.
  `R CMD check` passes with one NOTE, for the
  [`unlockBinding()`](https://rdrr.io/r/base/bindenv.html) that
  [`mask_httpuv()`](https://josiahparry.github.io/doorbell/reference/mask_httpuv.md)
  needs.
- `print.staticPath` and friends are defined by both doorbell and
  httpuv, so loading both prints “S3 methods overwritten”. Consider not
  registering them.

## Ideas

### A reactive web framework on doorbell (signals + htmx)

Sketch only. The pieces exist:
[`sse_channel()`](https://josiahparry.github.io/doorbell/reference/sse_channel.md)
pushes HTML fragments to every open page, ordinary routes receive input,
and htmx swaps fragments in without custom JavaScript (see
`inst/examples/chat.R`).

- **Signals.** A `signal(value)` holds state in R; `computed(fn)`
  derives from signals and re-runs when they change, as in Solid or
  Leptos.
- **Views bound to signals.** A view is a function returning HTML
  (htmltools tags). Binding it to a signal gives it an id and an SSE
  event name; when the signal changes, the view re-renders in R and the
  new fragment is published on a channel. The page holds
  `<div sse-swap="view-id">`, so only that fragment is replaced.
- **Input.** Forms and buttons use `hx-post` to routes that set signals.
  Setting a signal re-renders only the views that depend on it.
- **Per-user state.** A channel per session (cookie), or one shared
  channel for global state such as a live dashboard.
- **Why doorbell.** Rendering happens once per change, not per viewer:
  one `publish()` reaches every subscriber from Rust threads, and the
  page shell can be a
  [`fixed_response()`](https://josiahparry.github.io/doorbell/reference/http_response.md)
  or a cached route.
- **htmxr.** Its tag helpers could generate the `hx-*` and `sse-*`
  attributes, with doorbell providing the transport.
