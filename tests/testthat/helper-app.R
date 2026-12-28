curl_fetch_async <- function(
  url,
  # httr2 uses the default pool in the same R, and the two can get stuck.
  pool = curl::new_pool(),
  data = NULL,
  handle = curl::new_handle()
) {
  p <- promises::promise(function(resolve, reject) {
    curl::curl_fetch_multi(
      url,
      done = resolve,
      fail = reject,
      pool = pool,
      data = data,
      handle = handle
    )
  })

  finished <- FALSE
  poll <- function() {
    if (!finished) {
      curl::multi_run(timeout = 0, poll = TRUE, pool = pool)
      later::later(poll, 0.01)
    }
  }
  poll()

  p |>
    promises::finally(function() {
      finished <<- TRUE
    })
}


# Block until the promise is resolved/rejected. If resolved, return the value.
# If rejected, throw (yes throw, not return) the error.
extract <- function(promise) {
  promise_value <- NULL
  error <- NULL
  promises::then(
    promise,
    onFulfilled = function(value) promise_value <<- value,
    onRejected = function(reason) error <<- reason
  )

  while (!later::loop_empty()) {
    later::run_now()
  }
  if (!is.null(error)) {
    stop(error)
  } else {
    promise_value
  }
}


# Make an HTTP request using curl.
fetch <- function(url, handle = curl::new_handle(), gzip = TRUE) {
  if (!gzip) {
    # Disable gzip; this is often needed only because the unit tests predate
    # gzip support in httpuv
    curl::handle_setopt(handle, accept_encoding = NULL)
  }

  p <- curl_fetch_async(url, handle = handle)
  extract(p)
}

# Make an HTTP request using a socketConnection. Not as robust as fetch(), so
# we'll use this only when necessary.
http_request_con <- function(request, host, port) {
  resolve_fun <- NULL
  reject_fun <- NULL
  con <- NULL

  p <- promises::promise(function(resolve, reject) {
    resolve_fun <<- resolve
    reject_fun <<- reject
    con <<- socketConnection(host, port)
    # doorbell (hyper) rejects HTTP/0.9 request lines, so name a version.
    if (!grepl(" HTTP/[0-9.]+$", request[1])) {
      request <- c(
        paste(request[1], "HTTP/1.1"),
        "Connection: close",
        request[-1]
      )
    }
    writeLines(c(request, ""), con)
  })

  result <- NULL
  # finished <- FALSE
  poll <- function() {
    result <<- readLines(con)
    if (length(result) > 0) {
      resolve_fun(result)
    } else {
      later::later(poll, 0.01)
    }
  }
  poll()

  p <- p |>
    promises::finally(function() {
      close(con)
    })
  extract(p)
}


local_url <- function(path, port) {
  stopifnot(grepl("^/", path))
  paste0("http://127.0.0.1:", port, path)
}

raw_file_content <- function(filename) {
  size <- file.info(filename)$size
  readBin(filename, "raw", n = size)
}

# Given a POSIXct object, return a date string in the format required for a
# HTTP Date header. For example: "Wed, 21 Oct 2015 07:28:00 GMT"
http_date_string <- function(time) {
  weekday_names <- c("Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat")
  weekday_num <- as.integer(strftime(time, format = "%w", tz = "GMT"))
  weekday_name <- weekday_names[weekday_num + 1]

  month_names <- c(
    "Jan",
    "Feb",
    "Mar",
    "Apr",
    "May",
    "Jun",
    "Jul",
    "Aug",
    "Sep",
    "Oct",
    "Nov",
    "Dec"
  )
  month_num <- as.integer(strftime(time, format = "%m", tz = "GMT"))
  month_name <- month_names[month_num]

  strftime(
    time,
    paste0(weekday_name, ", %d ", month_name, " %Y %H:%M:%S GMT"),
    tz = "GMT"
  )
}

wait_for_server <- function(url, tries = 150) {
  for (i in seq_len(tries)) {
    r <- tryCatch(curl::curl_fetch_memory(url), error = function(e) NULL)
    if (!is.null(r)) {
      return(r)
    }
    Sys.sleep(0.1)
  }
  NULL
}

# Serve a router for the rest of the calling test.
local_app <- function(app, env = parent.frame()) {
  utils::capture.output(
    server <- suppressMessages(serve(
      app,
      port = 0,
      block = FALSE,
      open = FALSE
    ))
  )
  withr::defer(server$stop(), envir = env)
  server
}

# Send a request and return its status, headers and body text.
ask <- function(
  server,
  path,
  method = "GET",
  headers = list(),
  body = NULL
) {
  handle <- curl::new_handle(
    customrequest = method,
    path_as_is = TRUE,
    followlocation = FALSE
  )
  if (method == "HEAD") {
    curl::handle_setopt(handle, nobody = TRUE)
  }
  if (!is.null(body)) {
    curl::handle_setopt(handle, copypostfields = body)
  }
  curl::handle_setheaders(handle, .list = headers)
  r <- fetch(local_url(path, server$getPort()), handle = handle)
  list(
    status = r$status_code,
    headers = curl::parse_headers_list(r$headers),
    body = rawToChar(r$content),
    bytes = r$content
  )
}

# Run the event loop until `done()` is TRUE or 5 seconds pass.
run_until <- function(done) {
  start <- Sys.time()
  while (!done() && difftime(Sys.time(), start, units = "secs") < 5) {
    later::run_now(0.01)
  }
  done()
}

# The same after an interrupt, as the console does after Ctrl-C.
run_past_interrupts <- function(done) {
  end <- Sys.time() + 5
  while (!done() && Sys.time() < end) {
    tryCatch(run_until(done), interrupt = \(e) NULL)
  }
  done()
}
