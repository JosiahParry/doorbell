skip_if_not_installed("curl")
skip_if_not_installed("fiery")
skip_if_not_installed("callr")

# fiery runs its own blocking event loop, so it gets its own process.
start_fiery <- function(port) {
  callr::r_bg(
    function(port) {
      doorbell::mask_fiery()
      app <- fiery::Fire$new(host = "127.0.0.1", port = port)
      app$on("request", function(server, request, ...) {
        response <- request$respond()
        response$status <- 200L
        response$body <- paste("fiery on", request$path)
        response$type <- "text/plain"
      })
      app$ignite(block = TRUE, silent = TRUE)
    },
    args = list(port = port)
  )
}

test_that("fiery apps run on doorbell with mask_fiery()", {
  port <- randomPort()
  proc <- start_fiery(port)
  on.exit(proc$kill())

  r <- NULL
  for (i in 1:100) {
    r <- tryCatch(
      curl::curl_fetch_memory(local_url("/hello", port)),
      error = function(e) NULL
    )
    if (!is.null(r)) {
      break
    }
    Sys.sleep(0.1)
  }
  expect_false(is.null(r))
  expect_equal(r$status_code, 200)
  expect_identical(rawToChar(r$content), "fiery on /hello")
})

wait_for_server <- function(url, tries = 100) {
  for (i in seq_len(tries)) {
    r <- tryCatch(curl::curl_fetch_memory(url), error = function(e) NULL)
    if (!is.null(r)) {
      return(r)
    }
    Sys.sleep(0.1)
  }
  NULL
}

# Start a Shiny app on doorbell and run one session over WebSocket. Returns
# the page response and the session's messages.
shiny_session <- function(cache_page = NULL, app_dir = NULL) {
  port <- randomPort()
  proc <- callr::r_bg(
    function(port, cache_page, app_dir) {
      if (!is.null(app_dir)) {
        return(shiny::runApp(
          app_dir,
          port = port,
          launch.browser = FALSE,
          quiet = TRUE
        ))
      }
      doorbell::mask_shiny(cache_page = cache_page)
      app <- shiny::shinyApp(
        shiny::fluidPage(shiny::textOutput("out")),
        function(input, output, session) {
          output$out <- shiny::renderText("hello from shiny")
        }
      )
      shiny::runApp(app, port = port, launch.browser = FALSE, quiet = TRUE)
    },
    args = list(port = port, cache_page = cache_page, app_dir = app_dir)
  )
  on.exit(proc$kill())

  page <- wait_for_server(local_url("/", port))
  again <- curl::curl_fetch_memory(local_url("/", port))

  # A Shiny session: the server answers a WebSocket connection with its
  # config, then renders outputs once the client sends its inputs.
  messages <- character()
  ws <- websocket::WebSocket$new(
    sprintf("ws://127.0.0.1:%d/websocket/", port),
    autoConnect = FALSE
  )
  ws$onMessage(function(event) messages <<- c(messages, event$data))
  ws$onOpen(function(event) {
    ws$send('{"method":"init","data":{".clientdata_output_out_hidden":false}}')
  })
  ws$connect()
  start <- Sys.time()
  while (
    !any(grepl("hello from shiny", messages, fixed = TRUE)) &&
      difftime(Sys.time(), start, units = "secs") < 10
  ) {
    later::run_now(0.05)
  }
  ws$close()
  list(page = page, again = again, messages = messages)
}

test_that("Shiny apps run on doorbell with mask_shiny(), including sessions", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("websocket")
  s <- shiny_session()
  expect_false(is.null(s$page))
  expect_equal(s$page$status_code, 200)
  expect_match(rawToChar(s$page$content), "shiny", fixed = TRUE)
  expect_true(any(grepl("config", s$messages, fixed = TRUE)))
  expect_true(any(grepl("hello from shiny", s$messages, fixed = TRUE)))
})

test_that("mask_shiny(cache_page = ) serves the page from Rust and sessions still work", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("websocket")
  s <- shiny_session(cache_page = 60)
  headers <- curl::parse_headers_list(s$again$headers)
  expect_identical(headers$`x-doorbell-cache`, "HIT")
  expect_identical(s$again$content, s$page$content)
  expect_true(any(grepl("hello from shiny", s$messages, fixed = TRUE)))
})

test_that("mask_shiny() in app.R runs a deployed-style app on doorbell", {
  skip_if_not_installed("shiny")
  skip_if_not_installed("websocket")
  s <- shiny_session(app_dir = normalizePath(test_path("apps/shiny")))
  headers <- curl::parse_headers_list(s$again$headers)
  expect_identical(headers$`x-doorbell-cache`, "HIT")
  expect_true(any(grepl("hello from shiny", s$messages, fixed = TRUE)))
})

test_that("ambiorix apps run on doorbell with mask_ambiorix()", {
  skip_if_not_installed("ambiorix")
  port <- randomPort()
  proc <- callr::r_bg(
    function(port) {
      doorbell::mask_ambiorix()
      app <- ambiorix::Ambiorix$new(
        host = "127.0.0.1",
        port = port,
        log = FALSE
      )
      app$get("/users/:id", function(req, res) {
        res$send(paste("user", req$params$id))
      })
      app$start(open = FALSE)
    },
    args = list(port = port)
  )
  on.exit(proc$kill())

  r <- wait_for_server(local_url("/users/42", port))
  expect_false(is.null(r))
  expect_equal(r$status_code, 200)
  expect_identical(rawToChar(r$content), "user 42")
})

test_that("mask_httpuv('httpuv') redirects httpuv:: calls and can be undone", {
  original <- httpuv::startServer
  masked <- mask_httpuv("httpuv")
  on.exit(unmask_httpuv("httpuv"))
  expect_true("startServer" %in% masked)
  expect_identical(httpuv::startServer, doorbell::startServer)
  unmask_httpuv("httpuv")
  expect_identical(httpuv::startServer, original)
})

test_that("mask_httpuv() rebinds fiery's imports and unmask_httpuv() restores them", {
  imports <- parent.env(asNamespace("fiery"))
  masked <- mask_httpuv("fiery")
  on.exit(unmask_httpuv("fiery"))
  expect_true(all(c("startServer", "service", "stopServer") %in% masked))
  expect_identical(get("startServer", envir = imports), doorbell::startServer)
  unmask_httpuv("fiery")
  expect_identical(get("startServer", envir = imports), httpuv::startServer)
})
