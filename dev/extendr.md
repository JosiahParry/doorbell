# extendr findings

Everything here was run against extendr commit [f9ce13a](https://github.com/extendr/extendr/tree/f9ce13add3fcf4d31373c551de995c7490a79ec9) and R 4.6.1 on macOS arm64.
Paths are relative to `extendr/extendr-api/src`.

## Bugs

### 1. extendr reads latin1 strings as UTF-8, which is undefined behavior

```rust
#[extendr]
fn n_chars(x: &str) -> i32 { x.chars().count() as i32 }
```

```r
x <- "caf\xe9"
Encoding(x) <- "latin1"
n_chars(x)
```

Expected: `4`, from the string `café`.

Actual: Rust gets a `&str` with the bytes `63 61 66 e9`, which is not valid UTF-8.

Cause: `charsxp_to_str()` (`wrapper/rstr.rs:26`) calls `R_CHAR()` and then `std::str::from_utf8_unchecked()`.
It never looks at the encoding of the CHARSXP.
Every string conversion goes through it: `as_str()`, `as_str_vector()`, `Strings`, `&str` and `String` arguments.

Any R user on Windows, or with a file in latin1, can cause it without `unsafe` in the package.
In doorbell, `route_get("/", \() x)` sent the byte `e9` in a response that says it is UTF-8, and `doorbell:::encode_uri(x)` returns `caf%E9`.

Fix: check `Rf_getCharCE()`, or run the checked `from_utf8()`, and call `Rf_translateCharUTF8()` for the rest.
`extendr-ffi` binds neither R function today.
doorbell works around it with `to_utf8()` in `src/rust/src/util.rs`.

### 2. A cleared external pointer gives a confusing error at exit

R runs finalizers when it quits, in no useful order.
An R6 finalizer that calls a method on an extendr object can run after extendr has cleared the pointer.
The method then fails with:

```
expected non-null pointer in externalptr, instead ExternalPtr.set_class(["HttpServer"]
```

There is no way to ask an object whether its pointer is still valid, so doorbell wraps the call in `tryCatch()`.
An R-level check, such as `is_valid()`, and a message that names the type would help.

### 3. The table of protected objects grows while nothing is alive

`Ownership` keeps the slot of a released object until the table is full.
`garbage_collect()` then allocates `cur_index * 2 + 100000` slots, and `cur_index` counts the released ones.
The table goes from 100,000 slots to 300,000, 700,000 and 1.5 million, and never shrinks.

Test: protect and release 1,000,000 objects.
Expected: the table keeps its 100,000 slots.
Actual: it has 700,000.

[`extendr-ownership.patch`](extendr-ownership.patch) fixes this.
It removes an entry when its count reaches zero and uses the slot again, so the table grows only with the number of live objects.
The patch also hashes addresses with one multiplication, and adds the test above.
All tests of extendr-api pass with it (`cargo test -p extendr-api --features tests-all`).
I did not run the R package tests in `tests/extendrtests`.


| Process memory of doorbell after 900,000 requests | f9ce13a | With the patch |
| --- | ---: | ---: |
| Text | 262 MB | 161 MB |
| Read a header | 299 MB | 202 MB |
| JSON | 249 MB | 153 MB |

Both start at 120 MB.

## Performance

### 1. Protecting an object costs more than most of the work around it

Every `Robj` that extendr creates or clones goes through `Ownership` (`ownership.rs`).
Each one locks a mutex, and hashes the address with SipHash, twice in its life.
A profile of doorbell under load showed about 20% of R's thread in this code.

The patch for bug 3 makes this cheaper.
These are medians of seven runs that alternate between the two builds:

| Requests per second | f9ce13a | With the patch |
| --- | ---: | ---: |
| Text | 103,300 | 110,400 |
| Read a header | 67,600 | 83,400 |
| JSON | 32,900 | 36,600 |

A bigger change would store the slot in `Robj` next to the `SEXP`, as cpp11 does with its linked list, and need no hash table at all.
`Robj` is `#[repr(transparent)]`, so that changes its layout.

### 2. `$` copies the method on every call

```r
`$.Type` <- function(self, name) {
  func <- Type[[name]]
  environment(func) <- environment()
  func
}
```

`channel$subscribers()` takes 1.11 µs and `.Call(wrap__SseChannel__subscribers, channel)` takes 0.16 µs.

doorbell calls the slowest methods with `.Call(wrap__HttpRequest__send, ...)`.
extendr could generate closures that take `self` once, when the object is created, or a `$` that returns a cached one.

## Requests

### 1. Wake R from another thread

R waits on file descriptors registered with `addInputHandler()` when the console is idle.
doorbell needs that to answer requests from a background server, and gets it through `later::later_fd()`: its own socket wakes a thread in later, which writes to a pipe, which wakes R.

```rust
let handle = extendr_api::eventloop::on_readable(fd, || {
    // runs on R's main thread
});
// dropping `handle` calls removeInputHandler()
```

Async database drivers, file watchers and background jobs need the same.
It works on Unix only, and `addInputHandler()` is not in the documented R API, so check with R core first.

### 2. Lists without an `Robj` per element

`List::from_values()` and `#[derive(IntoList)]` protect each element before the list does.
A writer that puts values straight into an allocated list would skip that.
doorbell builds one list per batch, not one per request, to avoid it.

### 3. Doc comments for internal types

`/// @noRd` on a struct works only as the last line of its comment.
With text after it, roxygen2 reports `@noRd must not be followed by any text`, because the wrapper file keeps the order.
The generated wrapper then adds `@section Methods:`.
Writing `@noRd` when a comment has no `@export` would remove the need for it.

### 4. Optional fields in `#[derive(IntoList)]`

A struct with an `Option<String>` or `Nullable<String>` field does not compile, because `&Nullable<String>` has no conversion to `Robj`.
doorbell declares those fields as `Robj` and converts them by hand.

### 5. Read a string's declared encoding

A `&str` from extendr loses whether R marked the string as latin1.
The latin1 string `Ã©` and the UTF-8 string `é` have the same bytes, so Rust can't tell them apart.
doorbell calls `Encoding()` in R for text that isn't ASCII.
A method on `Rstr` would avoid the call.

### 6. Walk a nested list cheaply

doorbell checks a value before it writes JSON, because yyjsonr crashes on some of them.
The walk takes about 150 ns for each element, four times as long as writing the JSON, and most of that is protecting each element.
Borrowed access to list elements would remove the cost.

`Robj::as_str_iter()` also accepts a factor and returns its labels, although `is_string()` is `FALSE`.
The documentation could say so.
