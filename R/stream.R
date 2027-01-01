#' Stream a response
#'
#' Use `stream_response()` to send the body in chunks, for large exports,
#' newline-delimited JSON or Arrow data. `setup(stream)` is called after the status
#' and headers are sent.
#'
#' * `stream$send_chunks(next_chunk)`: call `next_chunk()` and send its value, until
#'   that is `NULL` or empty. Then end the response.
#' * `stream$send(data)`: send one chunk.
#' * `stream$close()`: end the response.
#' * `stream$on_close(callback)`: call a function after you or the client close the
#'   stream.
#'
#' A chunk is a raw or character vector, which is sent as it is, or any other
#' object, which is sent as a line of JSON.
#'
#' Use `send_chunks()` for files and rows. It is paused while 2 MB wait for a slow
#' client, so that R is free for other requests, and stopped when the client leaves.
#'
#' Use `send()` if you wait for something else between chunks, such as a language
#' model. Write `setup` with `coro::async()` and call `await(stream$send(data))`,
#' which is also paused for a slow client. Return from `setup` to close the stream.
#' If the client leaves, `setup` is stopped, and its `on.exit()` code is run. Each
#' `await()` costs about 0.2 ms.
#'
#' Without `await()`, all unsent data is kept in memory. In a plain function, call
#' `stream$close()` after the last `send()`, or the request never ends.
#'
#' Streams aren't compressed or cached.
#'
#' @param setup Function of the stream.
#' @inheritParams response
#' @return A stream, for a [route()] handler to return.
#' @seealso [stream_events()] for server-sent events, [send_stream()] for other
#'   frameworks.
#' @examples
#' send_rows <- function(stream) {
#'   row <- 0L
#'   stream$send_chunks(function() {
#'     if (row < 10000L) {
#'       row <<- row + 1000L
#'       paste0(row - 999:0, "\n")
#'     }
#'   })
#' }
#'
#' router() |>
#'   route_get("/rows", \() stream_response(send_rows, "text/csv"))
#' @examplesIf rlang::is_installed("coro")
#' # Wait a second for each result, and send it when it is ready.
#' send_squares <- coro::async(function(stream) {
#'   for (i in 1:3) {
#'     await(coro::async_sleep(1))
#'     await(stream$send(list(i = i, square = i^2)))
#'   }
#' })
#'
#' router() |>
#'   route_get("/squares", \() {
#'     stream_response(send_squares, "application/x-ndjson")
#'   })
#' @export
stream_response <- function(
  setup,
  content_type = "application/octet-stream",
  status = 200L,
  headers = list()
) {
  check_function(setup)
  check_string(content_type)
  structure(
    list(
      setup = setup,
      response = response(
        status = status,
        headers = headers,
        content_type = content_type
      )
    ),
    class = "doorbell_stream"
  )
}

#' Stream server-sent events
#'
#' Use `stream_events()` to send events to one client. Read them in a browser with
#' `new EventSource(url)`.
#'
#' * `stream$send(data, event = NULL, id = NULL, retry = NULL)`: send an event.
#'   Text is sent as it is, tags as HTML, and other objects as JSON, as in
#'   [as_response()].
#' * `stream$comment(text)`: send a line that clients ignore.
#' * `stream$close()` and `stream$on_close(callback)`: see [stream_response()].
#'
#' Write `setup` with `coro::async()` and call `await(stream$send(data))`, as in
#' [stream_response()]. It is stopped when the client leaves.
#'
#' A comment is sent after every 15 seconds without an event, so that proxies don't
#' close the connection. After a browser reconnects, read the last `id` it got from
#' `req$header("last-event-id")`.
#'
#' @inheritParams stream_response
#' @return A stream, for a [route()] handler to return.
#' @seealso [event_channel()] to send the same events to many clients.
#' @examplesIf rlang::is_installed("coro")
#' send_time <- coro::async(function(stream) {
#'   repeat {
#'     await(stream$send(format(Sys.time()), event = "tick"))
#'     await(coro::async_sleep(1))
#'   }
#' })
#'
#' router() |>
#'   route_get("/clock", \() stream_events(send_time))
#' @export
stream_events <- function(setup) {
  check_function(setup)
  structure(
    list(setup = setup, response = response()),
    class = "doorbell_events"
  )
}

#' Broadcast events to many clients
#'
#' Use an event channel as a [route()] handler. Publish an event once to send it to
#' every client, at the same cost in R for one client or ten thousand.
#'
#' * `channel$publish(data, event = NULL, id = NULL)`: send an event to every client.
#'   The value is the number of clients. `data` is converted as in
#'   [stream_events()].
#' * `channel$subscribers()`: count the clients.
#'
#' @param capacity Integer. How many events a slow client may fall behind.
#'   Clients that are further behind miss the oldest events, and get the number of
#'   missed events in a comment.
#' @return An event channel.
#' @examples
#' news <- event_channel()
#' app <- router() |> route_get("/news", news)
#' news$publish("The kettle is on", event = "headline")
#' @export
event_channel <- function(capacity = 256L) {
  check_number_whole(capacity, min = 1)
  SseChannel$new(as.integer(capacity))
}

# Replaces the generated method, which would pass `data` to 'Rust' unconverted.
SseChannel$publish <- function(data, event = NULL, id = NULL) {
  .Call(wrap__SseChannel__publish, self, event_text(data), event, id)
}

#' Stream from another framework
#'
#' Use `send_stream()` to send a stream in response to a 'fiery' or 'plumber2'
#' request. The response that you return afterward is ignored.
#'
#' Use `handle_events()` to turn `function(stream, ...)` into a 'plumber2' handler
#' that streams events. You can also use any argument of a 'plumber2' handler in the
#' function. In an annotated file, use the `@sse` tag instead:
#'
#' ```
#' #* @get /hello
#' #* @sse
#' function(stream) {
#'   stream$send("hello")
#'   stream$close()
#' }
#' ```
#'
#' @param request The framework's request object.
#' @param stream A [stream_response()] or [stream_events()].
#' @param handler Function. Its first argument is the stream.
#' @return `TRUE`, invisibly, for `send_stream()`, and a 'plumber2' handler for
#'   `handle_events()`.
#' @seealso [mask_plumber2()]
#' @examplesIf rlang::is_installed("plumber2")
#' library(plumber2)
#'
#' api() |>
#'   api_get("/hello", handle_events(function(stream) {
#'     stream$send("hello")
#'     stream$close()
#'   })) |>
#'   api_get("/rows", function(request) {
#'     rows <- stream_response(function(stream) {
#'       stream$send("1\n2\n")
#'       stream$close()
#'     })
#'     send_stream(request, rows)
#'     Break
#'   })
#' @export
send_stream <- function(request, stream) {
  if (!inherits(stream, c("doorbell_stream", "doorbell_events"))) {
    stop_input_type(stream, "a stream")
  }
  # The doorbell request is in a framework's request, or in its `origin`.
  origin <- tryCatch(request$origin, error = \(e) NULL)
  req <- if (is.environment(request) && env_has(request, ".ptr")) request$.ptr
  for (place in list(request, origin)) {
    if (is.environment(place) && env_has(place, "doorbell.request")) {
      req <- req %||% place$doorbell.request
    }
  }
  if (is.null(req)) {
    cli::cli_abort(c(
      "This app is not running on doorbell.",
      i = "Call {.fn mask_plumber2} or {.fn mask_fiery} before you start it."
    ))
  }
  start_stream(req, stream)
  invisible(TRUE)
}

#' @rdname send_stream
#' @export
handle_events <- function(handler) {
  check_function(handler)
  wanted <- formals(handler)[-1]
  given <- setdiff(names(wanted), "...")
  # 'plumber2' passes only the arguments a handler names, so the new handler
  # names the same ones.
  values <- set_names(lapply(given, as.name), given)
  if ("..." %in% names(wanted)) {
    values <- c(values, list(quote(...)))
  }
  new_function(
    c(
      exprs(request = ),
      wanted[setdiff(given, "request")],
      exprs(... = )
    ),
    expr({
      send_stream(
        !!quote(request),
        stream_events(function(stream) handler(stream, !!!values))
      )
      getExportedValue("plumber2", "Break")
    }),
    env(ns_env("doorbell"), handler = handler)
  )
}

start_stream <- function(req, stream) {
  response <- unclass(stream$response)
  is_events <- inherits(stream, "doorbell_events")
  ptr <- if (is_events) {
    req$start_sse(response)
  } else {
    req$start_stream(response)
  }
  if (!ptr$is_open()) {
    return(invisible())
  }
  source <- if (is_events) "stream_events()" else "stream_response()"
  state <- new.env(parent = emptyenv())
  assign(ptr$id(), state, envir = .doorbell$streams)
  close <- function() invisible(ptr$close())
  report <- function(e) {
    message("doorbell: error in ", source, ": ", conditionMessage(e))
    if (!is_events) {
      ptr$fail()
    }
  }
  # Most calls end at "room", so this is the shortest way there.
  has_room <- .doorbell$room
  handle <- list(
    send = if (is_events) {
      function(data, event = NULL, id = NULL, retry = NULL) {
        status <- .Call(
          wrap__SseStream__send,
          ptr,
          event_text(data),
          event,
          id,
          retry
        )
        if (status == "room") {
          return(invisible(has_room))
        }
        wait_until_room(state, status)
      }
    } else {
      function(data) {
        status <- .Call(wrap__ResponseStream__send, ptr, as_chunk(data))
        if (status == "room") {
          return(invisible(has_room))
        }
        wait_until_room(state, status)
      }
    },
    close = close,
    on_close = function(callback) {
      check_function(callback)
      state$callbacks <- c(state$callbacks, callback)
      invisible()
    }
  )
  if (is_events) {
    handle$comment <- function(text) {
      status <- ptr$comment(text)
      if (status == "room") {
        return(invisible(has_room))
      }
      wait_until_room(state, status)
    }
  } else {
    handle$send_chunks <- function(next_chunk) {
      check_function(next_chunk)
      done <- promises::promise(function(resolve, reject) {
        send_more <- function(...) {
          tryCatch(
            {
              # Other requests get a turn, even if the client is fast.
              pause_at <- proc.time()[[3]] + 0.01
              # `on_close()` may have closed the file that `next_chunk()` reads.
              status <- if (ptr$is_open()) "room" else "closed"
              while (status != "closed") {
                chunk <- next_chunk()
                if (NROW(chunk) == 0) {
                  break
                }
                status <- .Call(
                  wrap__ResponseStream__send,
                  ptr,
                  as_chunk(chunk)
                )
                if (status == "full") {
                  room <- wait_until_room(state, status)
                  promises::then(room, send_more, \(e) resolve(NULL))
                  return()
                } else if (proc.time()[[3]] > pause_at) {
                  later::later(send_more)
                  return()
                }
              }
            },
            error = report
          )
          close()
          resolve(NULL)
        }
        send_more()
      })
      invisible(done)
    }
  }
  result <- tryCatch(stream$setup(handle), error = function(e) {
    report(e)
    close()
    NULL
  })
  is_async <- inherits(stream$setup, "coro_async")
  is_promise <- is.object(result) && promises::is.promising(result)
  # A plain function can end with `stream$send()`, and send more later.
  if (is_promise && (is_async || !inherits(result, "doorbell_room"))) {
    promises::as.promise(result) |>
      promises::catch(function(e) {
        # The client can leave at any time, so that isn't an error.
        if (!inherits(e, "doorbell_stream_closed")) {
          report(e)
        }
      }) |>
      promises::finally(close)
  } else if (is_async) {
    # An async function returns no promise after a loop without a wait.
    close()
  }
  invisible()
}

# What `stream$send()` returns if the stream is full or closed: a promise that there
# is room for more. 'Rust' sends a `stream_room` event when there is.
wait_until_room <- function(state, status) {
  if (status == "full" && !is.null(state$room)) {
    return(invisible(state$room))
  }
  room <- promises::promise(function(resolve, reject) {
    if (status == "full") {
      state$resolve <- resolve
      state$reject <- reject
    } else {
      reject(stream_closed)
    }
  })
  # It isn't an error to call `send()` without waiting for it.
  promises::catch(room, \(e) NULL)
  class(room) <- c("doorbell_room", class(room))
  if (status == "full") {
    state$room <- room
  }
  invisible(room)
}

stream_closed <- error_cnd(
  "doorbell_stream_closed",
  message = "The stream is closed."
)

is_plain_text <- function(x) {
  is.character(x) && !is.object(x) && is.null(names(x))
}

# What `stream$send()` and `stream$send_chunks()` write: raw bytes and plain text
# as they are, and any other object as a line.
as_chunk <- function(x) {
  if (is.raw(x) || is_plain_text(x)) {
    x
  } else {
    paste0(event_text(x), "\n")
  }
}

# The text of an object, for an event.
event_text <- function(x) {
  if (is_plain_text(x)) {
    return(x)
  }
  if (is.null(x)) {
    return("null")
  }
  if (is.list(x) && !is.object(x)) {
    # The same as `as_response()` for a list, but faster.
    text <- write_json(x)
  } else {
    response <- as_response(x)
    if (inherits(response, "doorbell_response")) {
      response <- encode_response(response)
    }
    if (!inherits(response, "doorbell_response") || is.list(response$body)) {
      cli::cli_abort("Can't send {.obj_type_friendly {x}} as an event.")
    }
    text <- response$body %||% ""
  }
  if (is.raw(text)) {
    text <- rawToChar(text)
    Encoding(text) <- "UTF-8"
  }
  text
}
