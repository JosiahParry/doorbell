#' Offer routes as tools for language models
#'
#' `add_mcp()` adds an endpoint for the Model Context Protocol (MCP). A client such
#' as an AI assistant can list the tools of your app there, and call them.
#'
#' Write `@tool` in the comment above a [route()] to make it a tool. The other
#' tags are the same as for [add_openapi()], which you can also use, but don't
#' need:
#' * The name of the tool is the name of the handler. For a function without a
#'   name, write one, as in `@tool find_car`.
#' * The text is the description. A model reads it to decide when to call the tool.
#' * `@param`, `@query` and `@body` are the arguments. Each field of a `@body` list is
#'   one argument. Query parameters are optional, and so are the fields of a `PATCH`
#'   route.
#'
#' For each call, doorbell runs the layers of the endpoint, then those of the route,
#' then the handler. A layer from [add_layer()] that applies to both runs once. `req`
#' has the path, query and body from the arguments, and the headers and cookies that
#' the client sent to the endpoint. So a layer that checks a token also protects the
#' tool.
#'
#' The client gets the text, JSON, or image that the route sends. For a status of 400
#' or higher, it gets an error. It never sees the message of an R error, so use
#' [abort_request()] to tell a model what to change.
#'
#' Event channels, [stream_request()] and WebSockets can't be tools, and a tool can't
#' return a stream.
#'
#' # Who can call the tools
#'
#' Anyone who can reach the endpoint can call a tool without layers. Use `layers` to
#' check a token for the whole endpoint.
#'
#' Web pages can also send requests to `127.0.0.1`. The endpoint refuses requests
#' from a browser, unless [allow_cors()] allows the site.
#'
#' @inheritParams add_openapi
#' @param title String. The name of the server.
#' @param version String. The version of the server.
#' @param path String. Where to serve the tools.
#' @param layers List of functions that run before every request to `path`.
#' @return The router.
#' @examples
#' find_cars <- function(req) {
#'   mpg <- suppressWarnings(as.numeric(req$query$mpg %||% "0"))
#'   if (is.na(mpg)) {
#'     abort_request(400L, "`mpg` must be a number")
#'   }
#'   mtcars[mtcars$mpg >= mpg, ]
#' }
#'
#' router() |>
#'   #' Find cars that go far on a gallon of fuel
#'   #'
#'   #' @query mpg 30 # The fewest miles per gallon
#'   #' @tool
#'   route_get("/cars", find_cars) |>
#'   add_mcp("Cars")
#' @export
add_mcp <- function(
  router,
  title,
  version = "0.1.0",
  path = "/mcp",
  layers = list()
) {
  check_router(router)
  check_string(title)
  check_string(version)
  check_path(path)
  check_layers(layers)
  versions <- c("2026-07-28", "2025-11-25")
  about <- list(
    capabilities = list(tools = empty_object),
    serverInfo = list(name = title, version = version)
  )
  send_error <- function(id, code, message, status = 400L, ...) {
    error <- list(code = code, message = message, ...)
    response(list(jsonrpc = "2.0", id = id, error = error), status = status)
  }

  # `tools` gets its values when the server starts. The handler runs before the
  # layers, so it must not run the code of a tool. It returns the call instead.
  new_handler <- function(tools) {
    function(req) {
      message <- req$body
      if (!is.list(message) || !is_string(message$method)) {
        abort_request(400L)
      }
      id <- message$id
      method <- message$method
      params <- message$params
      # A message without an id is a notification, so send no answer.
      if (is.null(id)) {
        return(response(status = 202L))
      }

      version <- req$header("mcp-protocol-version") %||% versions[[2]]
      if (!version %in% versions) {
        data <- list(supported = versions, requested = version)
        return(send_error(id, -32022L, "Unsupported version", data = data))
      }
      # Clients of the newest version repeat these in headers. They have to match.
      is_new <- version == versions[[1]]
      in_body <- c(
        params$`_meta`$`io.modelcontextprotocol/protocolVersion`,
        method,
        if (method == "tools/call") params$name
      )
      in_headers <- c(version, req$header("mcp-method"), req$header("mcp-name"))
      if (is_new && !identical(in_body, in_headers)) {
        return(send_error(id, -32020L, "The headers don't match the body"))
      }

      # Only the newest version has the last fields. A client may keep the answer
      # for a minute.
      send <- function(result, ...) {
        if (is_new) {
          result <- c(result, resultType = "complete", ...)
        }
        list(jsonrpc = "2.0", id = id, result = result)
      }
      if (method == "tools/call") {
        tool <- if (is_string(params$name)) tools$all[[params$name]]
        if (is.null(tool)) {
          return(send_error(id, -32602L, "Unknown tool", status = 200L))
        }
        args <- as.list(params$arguments)
        if (length(args) > 0 && !is_named(args)) {
          return(send_error(id, -32602L, "Name the arguments", status = 200L))
        }
        send_value <- function(value) {
          body <- value$body
          if (is.list(body)) {
            body <- readBin(body$file, "raw", file.size(body$file))
          }
          type <- media_type(header_type(value$headers) %||% "")
          media <- sub("/.*", "", type)
          is_error <- !inherits(value, "doorbell_response") ||
            value$status >= 400L
          content <- if (!inherits(value, "doorbell_response")) {
            list(type = "text", text = "This tool can't send a stream.")
          } else if (is.raw(body) && media %in% c("image", "audio")) {
            list(type = media, data = rawToBase64(body), mimeType = type)
          } else if (length(body) > 0) {
            text <- if (!is.raw(body)) {
              paste(enc2utf8(body), collapse = "\n")
            } else if (!any(body == 0)) {
              rawToChar(body)
            }
            if (is.null(text) || !validUTF8(text)) {
              is_error <- TRUE
              text <- sprintf("This tool can't send %s.", type)
            }
            Encoding(text) <- "UTF-8"
            list(type = "text", text = sub("\n$", "", text))
          }
          send(list(
            content = if (is.null(content)) list() else list(content),
            isError = is_error
          ))
        }
        # A request, or a response about a wrong argument.
        tool_req <- tool$new_request(req$.ptr, args)
        if (inherits(tool_req, "doorbell_response")) {
          return(send_value(tool_req))
        }
        call <- function(req) {
          value <- tool$call(req)
          if (is_promising(value)) {
            promises::then(value, send_value)
          } else {
            send_value(value)
          }
        }
        return(structure(
          list(req = tool_req, call = call, shared = tool$shared),
          class = "doorbell_tool_call"
        ))
      }
      result <- switch(
        method,
        initialize = c(protocolVersion = versions[[2]], about),
        ping = empty_object,
        `server/discover` = c(list(supportedVersions = versions), about),
        `tools/list` = list(tools = unname(lapply(tools$all, `[[`, "about")))
      )
      if (is.null(result)) {
        status <- if (is_new) 404L else 200L
        return(send_error(id, -32601L, "Method not found", status))
      }
      send(result, ttlMs = 60000L, cacheScope = "private")
    }
  }
  router$mcp <- list(
    path = path,
    layers = c(router$layers, layers),
    new_handler = new_handler
  )
  router
}
