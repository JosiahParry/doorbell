#' Start a server
#'
#' @param router A [router()].
#' @param host String. Address to listen on. Use `"127.0.0.1"` for connections from
#'   this computer only, and `"0.0.0.0"` for connections from any.
#' @param port Integer. Port to listen on, or `0` for any free port.
#' @param block Bool. Keep serving until you interrupt R? If `FALSE`, `serve()`
#'   returns and the server responds to requests whenever R is idle.
#' @param open Bool. Open the app in a browser?
#' @return The server, invisibly. It has these methods:
#' * `$url()`: the address to open
#' * `$getPort()`: the port
#' * `$isRunning()`: `TRUE` until you stop it
#' * `$stop()`: stop the server and close its connections
#' @seealso [stopAllServers()]
#' @examplesIf rlang::is_installed("curl")
#' server <- router() |>
#'   route_get("/health", "ok") |>
#'   serve(port = 0, block = FALSE)
#'
#' response <- curl::curl_fetch_memory(paste0(server$url(), "/health"))
#' rawToChar(response$content)
#'
#' server$stop()
#' @export
serve <- function(
  router,
  host = "127.0.0.1",
  port = 8080L,
  block = !interactive(),
  open = interactive()
) {
  if (!is.null(launch$active)) {
    host <- launch$host %||% host
    port <- launch$port %||% port
    block <- TRUE
    open <- FALSE
  }
  check_router(router)
  check_string(host)
  check_number_whole(port, min = 0, max = 65535)
  check_bool(block)
  check_bool(open)
  server <- RouterServer$new(router, host, port, current_env())
  cli::cli_inform("Serving on {.url {server$url()}}")
  if (open) {
    utils::browseURL(server$url())
  }
  if (block) {
    on.exit(server$stop())
    service(0)
  }
  invisible(server)
}

RouterServer <- R6Class(
  "RouterServer",
  cloneable = FALSE,
  inherit = Server,
  public = list(
    initialize = function(router, host, port, call) {
      private$host <- host
      compiled <- compile_router(router, call = call)
      withCallingHandlers(
        private$launch_handlers(
          list(routes = compiled$handlers),
          normalizeStaticPaths(router$static),
          staticPathOptions(),
          function(id, handlers, paths, opts) {
            HttpServer$start_tcp(
              id,
              host,
              as.integer(port),
              FALSE,
              TRUE,
              use_gzip(),
              paths,
              opts,
              compiled$table,
              FALSE,
              max_body_bytes(),
              router$cors
            )
          }
        ),
        simpleError = \(e) stop_listening(e, host, port, call)
      )
      private$port <- private$handle$port()
    },
    getHost = function() private$host,
    getPort = function() private$port,
    url = function() {
      host <- switch(
        private$host,
        `0.0.0.0` = "127.0.0.1",
        `::` = "::1",
        private$host
      )
      if (grepl(":", host, fixed = TRUE)) {
        host <- sprintf("[%s]", host)
      }
      sprintf("http://%s:%s", host, private$port)
    },
    print = function(...) {
      state <- if (private$running) "running" else "stopped"
      cat("<server> ", self$url(), " (", state, ")\n", sep = "")
      invisible(self)
    }
  ),
  private = list(host = NULL, port = NULL)
)

# Say what to do when the address isn't free.
stop_listening <- function(error, host, port, call) {
  why <- conditionMessage(error)
  prefix <- "Failed to create server: "
  if (!startsWith(why, prefix)) {
    return()
  }
  is_ours <- function(server) {
    inherits(server, c("RouterServer", "WebServer")) &&
      server$getPort() == port
  }
  cli::cli_abort(
    c(
      "Can't listen on {.val {host}}, port {.val {port}}.",
      x = sub(prefix, "", why, fixed = TRUE),
      i = if (any(vapply(listServers(), is_ours, NA))) {
        "This R session has a server there. Stop it with
         {.run doorbell::stopAllServers()}."
      } else if (port > 0) {
        "Try another {.arg port}, or {.code port = 0} for any free one."
      }
    ),
    call = call
  )
}
