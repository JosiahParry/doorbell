# An HTTP request as seen from R.

Fields are read lazily from Rust: nothing is copied into R until the app
asks for it.

## Usage

``` r
HttpRequest
```

## Methods

### Method `id`

Unique id of this request within the R session, as a string.

### Method `query`

The query string including its leading `?`, or `""`.

### Method `header`

A single header (case-insensitive), or `NULL` if absent.

### Method `headers`

All headers as a named character vector with lowercase names.

### Method `body`

The request body as a raw vector.

### Method `rook_vars`

The CGI-style variables of a Rook request environment.

Returns `list(vars, headers, has_body)`: every Rook string variable as
one named character vector, the `HEADERS` vector, and whether there is a
body. Three R objects per request instead of one per variable.

### Method `respond`

Send the response. Accepts a Rook-style response list. Returns `FALSE`
if the client already went away.

### Method `start_sse`

Answer with an event stream and return its handle. The response headers
go out now; events follow as they are sent.

### Method `start_stream`

Answer with a streamed body and return its handle. `response` gives the
status and headers, which go out now; chunks follow as they are written.

### Method `proceed`

After `onHeaders`: continue reading the body.
