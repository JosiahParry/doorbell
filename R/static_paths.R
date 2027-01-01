#' Describe a directory of files to serve
#'
#' Use these in the `staticPaths` element of an [startServer()] app. For a
#' router, use [route_static()].
#'
#' Files are served without R, so people can load them while R is busy. Use
#' `excludeStaticPath()` to handle a path inside a served directory in R instead.
#'
#' The default for an option that is `NULL` is in [staticPathOptions()].
#'
#' @param path String. The directory.
#' @inheritParams staticPathOptions
#' @return A `staticPath` object.
#' @examples
#' site <- system.file("example-static-site", package = "doorbell")
#' app <- list(staticPaths = list(
#'   "/" = staticPath(site, headers = list("Cache-Control" = "max-age=3600")),
#'   "/api" = excludeStaticPath()
#' ))
#' server <- startServer("127.0.0.1", 0, app)
#' server$stop()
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
    class = c("doorbell_static", "staticPath")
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
    class = c("doorbell_static", "staticPath")
  )
}

#' Set default options for static paths
#'
#' @param indexhtml Bool. Serve `index.html` for a directory?
#' @param fallthrough Bool. Send a request to R if there is no such file? If
#'   `FALSE`, clients get a 404 response.
#' @param html_charset String. Character set of HTML files, or `""` to leave it
#'   out.
#' @param headers Named list or character vector. Extra response headers.
#' @param validation String. A header to require in each request, written as
#'   `'"name" == "value"'`. Clients get a 403 response without it.
#' @param exclude Bool. Send every request to R? See [excludeStaticPath()].
#' @return A `staticPathOptions` object.
#' @examples
#' staticPathOptions(fallthrough = TRUE)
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
    class = c("doorbell_static_options", "staticPathOptions")
  ))
}

#' Convert to a staticPath
#'
#' @param path String or `staticPath` object.
#' @return A `staticPath` object.
#' @examples
#' as.staticPath(tempdir())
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
print.doorbell_static <- function(x, ...) {
  cat(format(x, ...), sep = "\n")
  invisible(x)
}

#' @export
format.doorbell_static <- function(x, ...) {
  paste0(
    "<staticPath>\n  Local path:        ",
    x$path,
    "\n",
    format_opts(x$options)
  )
}

#' @export
print.doorbell_static_options <- function(x, ...) {
  cat(format(x, ...), sep = "\n")
  invisible(x)
}

#' @export
format.doorbell_static_options <- function(x, ...) {
  sprintf("<staticPathOptions>\n%s", format_opts(x, empty = "<none>"))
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
  is.null(nms) || !all(nzchar(nms))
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
        p <- sprintf("/%s", p)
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
