#' Serve files from a directory
#'
#' Static paths are served entirely by Rust worker threads, so they keep
#' working while R is busy. `staticPath()` maps a URL prefix to a local
#' directory. `excludeStaticPath()` carves a prefix out of a static path so
#' that requests reach the app's `call` function instead.
#'
#' Any option left `NULL` is inherited from the server's
#' [staticPathOptions()].
#'
#' @param path The local directory.
#' @inheritParams staticPathOptions
#' @export
staticPath <- function(
  path,
  indexhtml = NULL,
  fallthrough = NULL,
  html_charset = NULL,
  headers = NULL,
  validation = NULL
) {
  if (!is.character(path) || length(path) != 1 || path == "") {
    stop("`path` must be a non-empty string.")
  }
  path <- enc2utf8(normalizePath(path, winslash = "/", mustWork = TRUE))
  structure(
    list(
      path = path,
      options = normalizeStaticPathOptions(staticPathOptions(
        indexhtml = indexhtml,
        fallthrough = fallthrough,
        html_charset = html_charset,
        headers = headers,
        validation = validation,
        exclude = FALSE
      ))
    ),
    class = "staticPath"
  )
}

#' @rdname staticPath
#' @export
excludeStaticPath <- function() {
  structure(
    list(
      path = "",
      options = staticPathOptions(
        indexhtml = NULL,
        fallthrough = NULL,
        html_charset = NULL,
        headers = NULL,
        validation = NULL,
        exclude = TRUE
      )
    ),
    class = "staticPath"
  )
}

#' Options for static paths
#'
#' @param indexhtml Serve `index.html` for requests to a directory?
#' @param fallthrough If a file doesn't exist, pass the request to the app
#'   (`TRUE`) instead of answering 404 from Rust (`FALSE`)?
#' @param html_charset Charset added to the `Content-Type` of HTML files;
#'   `""` adds none.
#' @param headers Extra response headers, as a named list or character
#'   vector.
#' @param validation Optional header check of the form `'"name" == "value"'`.
#'   Requests without a matching header get 403.
#' @param exclude Internal; see [excludeStaticPath()].
#' @export
staticPathOptions <- function(
  indexhtml = TRUE,
  fallthrough = FALSE,
  html_charset = "utf-8",
  headers = list(),
  validation = character(0),
  exclude = FALSE
) {
  normalizeStaticPathOptions(structure(
    list(
      indexhtml = indexhtml,
      fallthrough = fallthrough,
      html_charset = html_charset,
      headers = headers,
      validation = validation,
      exclude = exclude
    ),
    class = "staticPathOptions"
  ))
}

#' Convert to a staticPath
#'
#' @param path A directory or a `staticPath` object.
#' @keywords internal
#' @export
as.staticPath <- function(path) UseMethod("as.staticPath")

#' @export
as.staticPath.staticPath <- function(path) path

#' @export
as.staticPath.character <- function(path) staticPath(path)

#' @export
as.staticPath.default <- function(path) {
  stop(
    "Cannot convert object of class ",
    class(path)[1],
    " to a staticPath object."
  )
}

#' @export
print.staticPath <- function(x, ...) {
  cat(format(x, ...), sep = "\n")
  invisible(x)
}

#' @export
format.staticPath <- function(x, ...) {
  paste0(
    "<staticPath>\n  Local path:        ",
    x$path,
    "\n",
    format_opts(x$options)
  )
}

#' @export
print.staticPathOptions <- function(x, ...) {
  cat(format(x, ...), sep = "\n")
  invisible(x)
}

#' @export
format.staticPathOptions <- function(x, ...) {
  paste0("<staticPathOptions>\n", format_opts(x, empty = "<none>"))
}

format_opts <- function(x, empty = "<inherit>") {
  show <- function(opt) {
    if (is.null(opt) || length(opt) == 0) {
      empty
    } else if (!is.null(names(opt))) {
      paste0(
        "\n",
        paste0('    "', names(opt), '" = "', opt, '"', collapse = "\n")
      )
    } else {
      paste(as.character(opt), collapse = " ")
    }
  }
  paste0(
    "  Use index.html:    ",
    show(x$indexhtml),
    "\n",
    "  Fallthrough to R:  ",
    show(x$fallthrough),
    "\n",
    "  HTML charset:      ",
    show(x$html_charset),
    "\n",
    "  Extra headers:     ",
    show(x$headers),
    "\n",
    "  Validation params: ",
    show(x$validation),
    "\n",
    "  Exclude path:      ",
    show(x$exclude),
    "\n"
  )
}

any_unnamed <- function(x) {
  if (length(x) == 0) {
    return(FALSE)
  }
  nms <- names(x)
  is.null(nms) || any(!nzchar(nms))
}

# A named list of staticPath objects keyed by URL prefixes that start with
# "/" and have no trailing "/". Idempotent.
normalizeStaticPaths <- function(paths) {
  if (is.null(paths) || length(paths) == 0) {
    return(list())
  }
  if (any_unnamed(paths) || !(is.character(paths) || is.list(paths))) {
    stop(
      "paths must be a named character vector, a named list containing ",
      "strings and staticPath objects, or NULL."
    )
  }
  paths <- lapply(paths, as.staticPath)
  names(paths) <- vapply(
    names(paths),
    function(p) {
      p <- enc2utf8(p)
      if (!startsWith(p, "/")) {
        p <- paste0("/", p)
      }
      if (p != "/") {
        p <- sub("/+$", "", p)
      }
      p
    },
    ""
  )
  paths
}

# Put options into the shape the Rust side reads: headers as a named
# character vector, validation as c("==", name, value). NULL means inherit.
normalizeStaticPathOptions <- function(opts) {
  if (isTRUE(attr(opts, "normalized", exact = TRUE))) {
    return(opts)
  }

  if (!is.null(opts$html_charset) && length(opts$html_charset) == 0) {
    opts$html_charset <- ""
  }
  if (
    !is.null(opts$exclude) &&
      (!is.logical(opts$exclude) || length(opts$exclude) != 1)
  ) {
    stop("`exclude` option must be TRUE or FALSE.")
  }
  if (is.list(opts$headers)) {
    headers <- unlist(opts$headers, recursive = FALSE)
    if (length(headers) == 0) {
      headers <- stats::setNames(character(), character())
    }
    if (!is.character(headers) || any_unnamed(headers)) {
      stop("`headers` option must be a named list or character vector.")
    }
    opts$headers <- headers
  }
  if (!is.null(opts$validation)) {
    v <- opts$validation
    if (!is.character(v) || length(v) > 1) {
      stop(
        "`validation` option must be a character vector with zero or one element."
      )
    }
    if (length(v) == 1 && v == "") {
      v <- character()
    }
    if (length(v) == 1) {
      p <- tryCatch(parse(text = v)[[1]], error = function(e) NULL)
      ok <- is.call(p) &&
        length(p) == 3 &&
        identical(p[[1]], as.symbol("==")) &&
        is.character(p[[2]]) &&
        length(p[[2]]) == 1 &&
        is.character(p[[3]]) &&
        length(p[[3]]) == 1
      if (!ok) {
        stop("`validation` must be a string of the form: '\"xxx\" == \"yyy\"'")
      }
      v <- c("==", p[[2]], p[[3]])
    }
    opts$validation <- v
  }
  attr(opts, "normalized") <- TRUE
  opts
}
