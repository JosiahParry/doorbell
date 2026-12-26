#' Find a free port
#'
#' Tries random ports, except those that browsers refuse to open.
#'
#' @param min,max Integer. The lowest and highest port to try.
#' @param host String. Address to test.
#' @param n Integer. How many ports to try.
#' @return A port number. It is an error if none of the ports is free.
#' @examples
#' randomPort()
#' @export
randomPort <- function(min = 1024L, max = 49151L, host = "127.0.0.1", n = 20) {
  min <- max(1L, min)
  max <- min(max, 65535L)
  ports <- setdiff(seq.int(min, max), unsafe_ports)
  n <- min(n, length(ports))
  candidates <- if (n < 2) ports else sample(ports, n)
  for (port in candidates) {
    if (is_port_available(port, host)) return(port)
  }
  stop(structure(
    class = c("httpuv_unavailable_port", "error", "condition"),
    list(message = "Cannot find an available port.", call = sys.call())
  ))
}

is_port_available <- function(port, host = "127.0.0.1") {
  tryCatch(
    {
      s <- startServer(host, port, list(), quiet = TRUE)
      s$stop()
      TRUE
    },
    error = function(e) FALSE
  )
}

# Ports Chrome refuses to connect to.
unsafe_ports <- c(
  1,
  7,
  9,
  11,
  13,
  15,
  17,
  19,
  20,
  21,
  22,
  23,
  25,
  37,
  42,
  43,
  53,
  77,
  79,
  87,
  95,
  101,
  102,
  103,
  104,
  109,
  110,
  111,
  113,
  115,
  117,
  119,
  123,
  135,
  139,
  143,
  179,
  389,
  427,
  465,
  512,
  513,
  514,
  515,
  526,
  530,
  531,
  532,
  540,
  548,
  556,
  563,
  587,
  601,
  636,
  993,
  995,
  2049,
  3659,
  4045,
  6000,
  6665,
  6666,
  6667,
  6668,
  6669,
  6697
)

#' Serve a directory of files
#'
#' @param dir String. The directory.
#' @param host String. Address to listen on.
#' @param port Integer. Port to listen on. By default 7446, or a random port if
#'   that is taken.
#' @param ... Options for [staticPath()].
#' @param background Bool. Return at once and serve files in the background?
#' @param browse Bool. Open a browser?
#' @return The server, invisibly, if `background` is `TRUE`.
#' @examples
#' site <- system.file("example-static-site", package = "doorbell")
#' server <- runStaticServer(site, background = TRUE, browse = FALSE)
#' server$stop()
#' @export
runStaticServer <- function(
  dir = getwd(),
  host = "127.0.0.1",
  port = NULL,
  ...,
  background = FALSE,
  browse = interactive()
) {
  root <- staticPath(dir, ...)
  if (is.null(port)) {
    port <- if (is_port_available(7446, host)) 7446 else randomPort(host = host)
  } else {
    stopifnot(
      "`port` must be a single integer" = is.numeric(port) && length(port) == 1,
      "`port` must be an integer" = port == as.integer(port),
      "`port` must be between 1 and 65535" = port > 0 && port < 65536
    )
  }
  server <- startServer(host, port, list(staticPaths = list("/" = root)))
  message("Serving: '", dir, "'")
  message("View at: http://", host, ":", server$getPort())
  if (isTRUE(browse)) {
    try(utils::browseURL(sprintf("http://%s:%s", host, server$getPort())))
  }
  if (isTRUE(background)) {
    return(invisible(server))
  }
  on.exit(stopServer(server))
  message("Press Esc or Ctrl + C to stop the server")
  service(0)
}

#' Encode and decode URLs
#'
#' These match the JavaScript functions with the same names. `encodeURI()`
#' doesn't encode the characters that separate the parts of a URL, such as `/`,
#' `?`, `&`, and `#`, and `decodeURI()` doesn't decode them.
#'
#' @param value Character vector.
#' @return A UTF-8 character vector.
#' @examples
#' encodeURI("/caf\u00e9?x=a b")
#' encodeURIComponent("a/b")
#' decodeURIComponent("a%2Fb")
#' @export
encodeURI <- function(value) encode_uri(enc2utf8(as.character(value)))

#' @rdname encodeURI
#' @export
encodeURIComponent <- function(value) {
  encode_uri_component(enc2utf8(as.character(value)))
}

#' @rdname encodeURI
#' @export
decodeURI <- function(value) decode_uri(enc2utf8(as.character(value)))

#' @rdname encodeURI
#' @export
decodeURIComponent <- function(value) {
  decode_uri_component(enc2utf8(as.character(value)))
}

#' Encode a raw vector as base64
#'
#' @param x Raw vector.
#' @return A string.
#' @examples
#' rawToBase64(charToRaw("doorbell"))
#' @export
rawToBase64 <- function(x) b64::encode(x)

#' Do nothing
#'
#' Exists because 'httpuv' has a function with this name.
#'
#' @return `NULL`, invisibly.
#' @examples
#' getRNGState()
#' @keywords internal
#' @export
getRNGState <- function() invisible()
