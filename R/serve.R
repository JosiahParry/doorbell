#' Start a server
#'
#' Call `serve()` to print the routes and the address, and serve the app until you
#' press Ctrl-C.
#'
#' @param router A [router()].
#' @param host String. Address to listen on. Use `"127.0.0.1"` for connections from
#'   this computer only, and `"0.0.0.0"` for connections from any.
#' @param port Integer. Port to listen on, or `0` for any free port.
#' @param block Bool. Keep serving until you interrupt R? If `FALSE`, you can use the
#'   console, and requests are handled whenever R is idle.
#' @param open Bool. Open the app in a browser?
#' @return The server, invisibly. It has these methods:
#' * `$url()`: the address to open
#' * `$getPort()`: the port
#' * `$isRunning()`: `TRUE` until you stop it
#' * `$stop()`: stop the server and close its connections.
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
  block = TRUE,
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
  router <- add_described_routes(router)
  server <- RouterServer$new(router, host, port, current_env())
  print(router)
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
      # Give 'Rust' the route table. Handlers get a number, which each event
      # returns.
      answers_options <- vapply(router$routes, \(r) r$method == "OPTIONS", NA)
      if (!is.null(router$cors) && any(answers_options)) {
        cli::cli_abort(
          "{.fn allow_cors} answers every {.val OPTIONS} request, so a route can't.",
          call = call
        )
      }
      table <- HttpRouter$new()
      handlers <- list()
      pages <- .doorbell$pages
      # Adds what the event loop needs for one route, and returns its number:
      # * `run(ptr, params)` gives a value that reply() can send.
      # * `recover(error, ptr, params)` does too.
      # * `open(ws)` starts a WebSocket.
      # * `sessions` and `types` are for reply().
      #
      # `wrap_page()` comes from register_pages(). It wraps the handler of a
      # `GET` route.
      add_handler <- function(r, router, wrap_page = NULL) {
        route <- list(
          path = r$path,
          state = merge_values(router$state, r$state),
          types = merge_types(router$content_types, r$content_types),
          sessions = router$sessions,
          is_cached = !is.null(r$cache)
        )
        # For the log.
        place <- if (r$path == "/" && is.null(r$method)) {
          "the fallback"
        } else {
          paste(r$method, r$path)
        }
        # Building the call once keeps each request cheap and reports a misspelled
        # argument when the app starts. `extra` is the WebSocket or the error.
        compile <- function(f, what, extra = character()) {
          known <- c(extra, "req", "state")
          args <- formals(args(f))
          wanted <- intersect(names(args), known)
          required <- names(args)[vapply(args, is_missing, NA)]
          unknown <- setdiff(required, c(wanted, "..."))
          if (length(unknown) > 0) {
            name <- unknown[[1]]
            code <- if (name %in% path_params(route$path)) {
              sprintf("req$params$%s", name)
            } else if (name %in% c("params", "query", "body", "session")) {
              sprintf("req$%s", name)
            } else if (name %in% names(route$state)) {
              sprintf("state$%s", name)
            }
            cli::cli_abort(
              c(
                "{what} {.val {r$path}} asks for {.arg {unknown}}, which
                 doorbell doesn't pass.",
                i = "It can name {.arg {known}}.",
                i = if (!is.null(code)) "Use {.code {code}}."
              ),
              call = call
            )
          }
          values <- set_names(
            lapply(wanted, \(x) {
              if (x %in% c("req", "state")) as.name(x) else quote(extra)
            }),
            wanted
          )
          scope <- env(
            ns_env("doorbell"),
            f = f,
            state = route$state,
            route = route
          )
          run <- new_function(
            pairlist2(req = , extra = ),
            call2(quote(f), !!!values),
            scope
          )
          # The same call for a route without layers, where it is all that runs.
          # A handler can read `req` long after it returns, so make it first.
          call_f <- call2(quote(f), !!!values)
          if ("req" %in% wanted) {
            make_req <- quote(req <- new_request(ptr, params, route))
            call_f <- call2("{", make_req, call_f)
          }
          direct <- new_function(pairlist2(ptr = , params = ), call_f, scope)
          list(run = run, direct = direct)
        }
        is_streamed <- inherits(r$handler, "doorbell_stream_request")
        handler <- switch(
          r$type,
          handler = compile(
            r$handler,
            "The handler for",
            if (is_streamed) "stream"
          ),
          socket = compile(r$handler, "The handler for", "ws")
        )
        layers <- lapply(
          seq_along(r$layers),
          \(i) compile(r$layers[[i]], paste("Layer", i, "of"))$run
        )
        on_error <- r$on_error %||% router$on_error
        if (!is.null(on_error)) {
          on_error <- compile(on_error, "The error handler for", "error")$run
        }

        request <- function(ptr, params) new_request(ptr, params, route)

        # `req` is a promise, because only `on_error` needs it.
        recover <- function(error, req) {
          error <- as_condition(error)
          if (is.null(on_error) || inherits(error, "doorbell_abort")) {
            return(error_reply(error, place))
          }
          attempt(on_error(req, error), function(e) {
            e <- as_condition(e)
            if (!inherits(e, "doorbell_abort")) {
              log_error(error, place)
              message("doorbell: the error handler also failed")
            }
            error_reply(e, place)
          })
        }

        # What to do once the layers let the request through.
        finish <- if (is_streamed) {
          function(req) {
            handler$run(
              req,
              list(next_chunk = function() {
                promises::promise(function(resolve, reject) {
                  id <- req$.ptr$next_chunk()
                  waiting <- list(resolve = resolve, reject = reject)
                  assign(id, waiting, envir = .doorbell$chunks)
                  arm_doorbell()
                })
              })
            )
          }
        } else if (r$type == "handler") {
          handler$run
        } else {
          \(req) proceed
        }
        if (!is.null(r$tool)) {
          # Run the route for an MCP client. The endpoint runs the `shared` layers.
          tools <- r$tool$tools
          shared <- seq_len(r$tool$n_shared)
          own <- layers[setdiff(seq_along(layers), shared)]
          encode <- function(value) {
            value <- as_response(value)
            if (is_promising(value)) {
              promises::then(value, encode)
            } else {
              encode_response(value, route$types)
            }
          }
          tools$all[[r$tool$about$name]] <- list(
            about = r$tool$about,
            shared = layers[shared],
            call = function(req) {
              attempt(
                encode(run_layers(own, req, finish)),
                \(e) encode(recover(e, req))
              )
            },
            # `ptr` is the request to add_mcp(), so layers see its headers. The rest
            # comes from `args`.
            new_request = function(ptr, args) {
              places <- r$tool$places
              unknown <- setdiff(names(args), names(places))
              if (length(unknown) > 0) {
                return(response(
                  sprintf("There is no argument `%s`.", unknown[[1]]),
                  status = 400L
                ))
              }
              # Paths and queries are text.
              in_url <- places[names(args)] %in% c("path", "query")
              text <- lapply(args[in_url], \(x) {
                x <- unlist(x)
                if (is.logical(x)) {
                  tolower(x)
                } else if (is.numeric(x)) {
                  format(x, digits = 15, scientific = FALSE, trim = TRUE)
                } else {
                  as.character(x)
                }
              })
              types <- path_types(r$path)
              params <- set_names(
                text[names(types)],
                names(types)
              )
              path <- untyped_path(r$path)
              for (name in names(params)) {
                value <- params[[name]]
                if (!is_string(value) || !nzchar(value)) {
                  return(response(
                    sprintf("The argument `%s` must be one value.", name),
                    status = 400L
                  ))
                }
                type <- types[[name]]
                if (!is.na(type)) {
                  typed <- read_param(enc2utf8(value), type)
                  if (is.null(typed)) {
                    return(response(
                      sprintf(
                        "The argument `%s` must be a %s.",
                        name,
                        if (type == "int") "whole number" else "number"
                      ),
                      status = 400L
                    ))
                  }
                  params[[name]] <- typed
                }
                path <- sub(
                  sprintf("{%s}", name),
                  encodeURIComponent(value),
                  path,
                  fixed = TRUE
                )
                path <- sub(
                  sprintf("{*%s}", name),
                  encodeURI(value),
                  path,
                  fixed = TRUE
                )
              }
              query <- text[places[names(text)] == "query" & lengths(text) > 0]
              query_string <- paste0(
                encodeURIComponent(rep(names(query), lengths(query))),
                "=",
                encodeURIComponent(as.character(unlist(query))),
                recycle0 = TRUE
              )
              query_string <- if (length(query) > 0) {
                paste0("?", paste(query_string, collapse = "&"))
              } else {
                ""
              }
              body <- if ("field" %in% places) {
                args[places[names(args)] == "field"]
              } else {
                args$body
              }
              bytes <- if (is.null(body)) {
                raw()
              } else if (is_string(body)) {
                charToRaw(enc2utf8(body))
              } else {
                write_json(body)
              }
              req <- request(ptr, params)
              req$query <- query
              req$query_string <- \() query_string
              req$method <- \() r$method
              req$path <- \() path
              req$body <- body
              req$body_raw <- \() bytes
              req$body_length <- \() length(bytes)
              req
            }
          )
        }
        is_page <- !is.null(wrap_page) &&
          identical(r$method, "GET") &&
          is.null(r$cache) &&
          !inherits(r$handler, "doorbell_constant")
        if (is_page) {
          finish <- wrap_page(
            handler$run,
            list(state = route$state, check = function(req, page) {
              later <- request(req$.ptr, page$params)
              later$query <- page$query
              later$query_string <- page$query_string
              later$path <- page$path
              attempt(run_layers(layers, later, \(req) NULL), \(e) {
                error_reply(e, place)
              })
            })
          )
        }
        direct <- handler$direct
        # Wrapping the handler here costs nothing for the other routes.
        if (r$type == "handler" && !is.null(r$sends)) {
          untyped <- finish
          finish <- \(req) with_type(untyped(req), r$sends)
          direct <- \(ptr, params) {
            with_type(handler$direct(ptr, params), r$sends)
          }
        }

        run <- if (isTRUE(r$is_mcp)) {
          function(ptr, params) {
            run_layers(layers[1], request(ptr, params), function(req) {
              answer <- tryCatch(handler$run(req), error = identity)
              if (!inherits(answer, "doorbell_tool_call")) {
                return(run_layers(layers[-1], req, \(req) {
                  if (is_condition(answer)) stop(answer) else answer
                }))
              }
              # One request goes through all layers, so each one runs once.
              shared <- answer$shared
              others <- layers[-seq_len(1 + length(shared))]
              run_layers(c(shared, others), answer$req, answer$call)
            })
          }
        } else if (length(layers) > 0 || is_streamed) {
          \(ptr, params) run_layers(layers, request(ptr, params), finish)
        } else if (is_page) {
          function(ptr, params) {
            req <- request(ptr, params)
            finish(req)
          }
        } else {
          direct
        }

        handlers[[length(handlers) + 1L]] <<- list(
          run = run,
          recover = \(error, ptr, params) recover(error, request(ptr, params)),
          request = request,
          open = \(ws) handler$run(ws$request, ws),
          is_gated = length(layers) > 0,
          place = place,
          sessions = route$sessions,
          types = route$types
        )
        length(handlers)
      }
      max_bytes <- getOption("doorbell.cache_max_bytes", 64 * 1024^2)
      add_to_table <- function(r, router, wrap_page = NULL) {
        checked <- length(r$layers) > 0
        if (r$type == "fixed") {
          value <- r$handler
          constant <- r
          constant$type <- "handler"
          constant$handler <- structure(\() value, class = "doorbell_constant")
          if (checked) {
            r <- constant
          } else {
            if (!is.null(r$tool)) {
              # 'Rust' sends the response, but the tool needs a function.
              add_handler(constant, router)
            }
            types <- merge_types(router$content_types, r$content_types)
            r$handler <- encode_response(r$handler, types)
          }
        }
        switch(
          r$type,
          fixed = table$fixed(r$method, r$path, unclass(r$handler)),
          channel = table$channel(
            r$method,
            r$path,
            r$handler,
            if (checked) add_handler(r, router) else 0L
          ),
          socket = {
            id <- add_handler(r, router)
            table$socket(r$path, id, r$origins, handlers[[id]]$is_gated)
          },
          handler = table$handler(
            r$method,
            r$path,
            add_handler(r, router, wrap_page),
            r$cache %||% 0,
            max_bytes,
            inherits(r$handler, "doorbell_stream_request")
          )
        )
      }
      withCallingHandlers(
        {
          for (r in router$routes) {
            add_to_table(r, router, pages$wrap)
          }
          for (r in pages$routes$routes) {
            add_to_table(r, pages$routes)
          }
        },
        # An error from 'Rust' has an internal call.
        simpleError = \(e) cli::cli_abort("{conditionMessage(e)}", call = call)
      )
      if (!is.null(router$fallback)) {
        fallback <- list(
          type = "handler",
          path = "/",
          handler = router$fallback,
          layers = router$fallback_layers
        )
        table$fallback(
          add_handler(fallback, router),
          inherits(router$fallback, "doorbell_stream_request")
        )
      }
      withCallingHandlers(
        private$launch_handlers(
          list(routes = handlers),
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
              table,
              FALSE,
              max_body_bytes(),
              router$cors
            )
          }
        ),
        # Say what to do when the address isn't free.
        simpleError = function(e) {
          why <- conditionMessage(e)
          prefix <- "Failed to create server: "
          if (!startsWith(why, prefix)) {
            return()
          }
          is_ours <- vapply(
            listServers(),
            \(x) {
              inherits(x, c("RouterServer", "WebServer")) && x$getPort() == port
            },
            NA
          )
          cli::cli_abort(
            c(
              "Can't listen on {.val {host}}, port {.val {port}}.",
              x = sub(prefix, "", why, fixed = TRUE),
              i = if (any(is_ours)) {
                "This R session has a server there. Stop it with
                 {.run doorbell::stopAllServers()}."
              } else if (port > 0) {
                "Try another {.arg port}, or {.code port = 0} for any free one."
              }
            ),
            call = call
          )
        }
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
