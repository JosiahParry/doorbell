skip_if_not_installed("curl")
skip_if_not_installed("ellmer")

json <- c("content-type" = "application/json")
form <- c("content-type" = "application/x-www-form-urlencoded")

example_code <- function(name) {
  file <- system.file("examples", paste0(name, ".R"), package = "doorbell")
  parse(file, keep.source = TRUE)
}

# Run an example up to its last line, which starts the server.
example_app <- function(name) {
  code <- example_code(name)
  env <- new.env(parent = globalenv())
  for (line in code[-length(code)]) {
    eval(line, env)
  }
  local_app(env$app, env = parent.frame())
}

# Run a whole example in another process, on a free port.
start_example <- function(name, env = parent.frame()) {
  skip_if_not_installed("callr")
  port <- randomPort()
  code <- example_code(name)
  code[[length(code)]]$port <- port
  # The other process needs the same doorbell as this one.
  is_dev <- isNamespaceLoaded("pkgload") && pkgload::is_dev_package("doorbell")
  source <- if (is_dev) pkgload::pkg_path(getNamespaceInfo("doorbell", "path"))
  process <- callr::r_bg(
    function(code, source) {
      if (!is.null(source)) {
        pkgload::load_all(source, compile = FALSE, quiet = TRUE)
      }
      for (line in code) {
        eval(line, globalenv())
      }
    },
    args = list(code = code, source = source)
  )
  withr::defer(process$kill(), envir = env)
  for (i in 1:600) {
    is_up <- tryCatch(
      {
        curl::curl_fetch_memory(local_url("/", port))
        TRUE
      },
      error = \(e) FALSE
    )
    if (is_up) {
      return(list(getPort = \() port))
    }
    if (!process$is_alive()) {
      process$get_result()
    }
    Sys.sleep(0.05)
  }
  stop(name, ".R did not start")
}

send_message <- function(server, path, method, params = NULL, headers = NULL) {
  message <- list(jsonrpc = "2.0", id = 1L, method = method)
  message$params <- params
  body <- yyjsonr::write_json_str(message, auto_unbox = TRUE)
  r <- ask(server, path, "POST", c(json, headers), body)
  r$json <- yyjsonr::read_json_str(r$body, arr_of_objs_to_df = FALSE)
  r
}

test_that("mcp.R serves its tools to clients with the token", {
  s <- example_app("mcp")
  expect_identical(ask(s, "/cars")$status, 200L)
  expect_identical(ask(s, "/mcp")$status, 405L)
  expect_identical(ask(s, "/mcp", "POST", json, "{}")$status, 401L)
  token <- c(authorization = "Bearer secret")
  site <- c(token, origin = "https://example.com")
  expect_identical(ask(s, "/mcp", "POST", c(json, site), "{}")$status, 403L)
  expect_identical(ask(s, "/mcp", "POST", c(json, token), "{}")$status, 400L)

  send <- function(method, ..., headers = NULL) {
    send_message(s, "/mcp", method, list(...), c(token, headers))$json
  }
  r <- send("initialize", protocolVersion = "2025-11-25")$result
  expect_identical(r$protocolVersion, "2025-11-25")
  started <- "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}"
  r <- ask(s, "/mcp", "POST", c(json, token), started)
  expect_identical(r$status, 202L)
  expect_identical(r$body, "")

  described <- send("tools/list")$result$tools
  expect_identical(described[[1]]$name, "find_cars")
  expect_identical(described[[1]]$inputSchema$required, "min_mpg")
  r <- send("tools/call", name = "find_cars", arguments = list(min_mpg = 33))
  expect_identical(r$result$content[[1]]$text, "Toyota Corolla")
  expect_false(r$result$isError)
  r <- send("tools/call", name = "find_cars", arguments = list(min_mpg = "a"))
  expect_true(r$result$isError)
  expect_match(r$result$content[[1]]$text, "must be a number")
  expect_identical(send("tools/call", name = "nope")$error$code, -32602L)
  expect_identical(send("prompts/list")$error$code, -32601L)
})

test_that("mcp.R checks the headers of the newest protocol", {
  s <- example_app("mcp")
  send <- function(method, name = NULL, says = method, version = "2026-07-28") {
    headers <- c(
      authorization = "Bearer secret",
      "mcp-protocol-version" = version,
      "mcp-method" = says,
      "mcp-name" = name
    )
    meta <- list(`io.modelcontextprotocol/protocolVersion` = version)
    params <- list(`_meta` = meta, name = name)
    send_message(s, "/mcp", method, params, headers)
  }
  r <- send("server/discover")$json$result
  expect_identical(r$supportedVersions, c("2026-07-28", "2025-11-25"))
  expect_identical(r$resultType, "complete")
  r <- send("tools/call", name = "count_cars")$json$result
  expect_identical(r$content[[1]]$text, "32")
  r <- send("tools/list", says = "tools/call")
  expect_identical(r$status, 400L)
  expect_identical(r$json$error$code, -32020L)
  r <- send("tools/list", version = "2030-01-01")
  expect_identical(r$status, 400L)
  expect_identical(r$json$error$code, -32022L)
  expect_identical(send("prompts/list")$status, 404L)
})

test_that("mcptools connects to mcp.R and to its own server on doorbell", {
  skip_if_not_installed("mcptools")
  connect <- function(server, name) {
    url <- local_url("/mcp", server$getPort())
    headers <- list(Authorization = "Bearer secret")
    entry <- list(type = "http", url = url, headers = headers)
    config <- withr::local_tempfile(fileext = ".json")
    servers <- list(mcpServers = setNames(list(entry), name))
    writeLines(yyjsonr::write_json_str(servers, auto_unbox = TRUE), config)
    tools <- suppressMessages(mcptools::mcp_tools(config))
    tools[vapply(tools, \(tool) tool@name, "") == "count_cars"]
  }
  mine <- connect(start_example("mcp"), "mine")
  expect_equal(as.numeric(mine[[1]]()), 32)

  server <- start_example("mcp-mcptools")
  theirs <- connect(server, "theirs")
  count <- theirs[[length(theirs)]]
  expect_equal(as.numeric(count(cylinders = 4L)), 11)
  # httpuv writes `Allow`, and doorbell `allow`.
  r <- curl::curl_fetch_memory(local_url("/mcp", server$getPort()))
  expect_match(rawToChar(r$headers), "\nallow: POST", fixed = TRUE)
})

test_that("llm-chat.R streams answers and remembers each visitor", {
  skip_if_not_installed("coro")
  skip_if_not_installed("basecoat", "0.1.0")
  model <- start_example("llm-fake-model")
  withr::local_envvar(
    DOORBELL_SESSION_KEY = create_session_key(),
    MODEL_URL = local_url("/v1", model$getPort()),
    MODEL_API_KEY = "test-key"
  )
  withr::local_options(ellmer_max_tries = 1)
  s <- example_app("llm-chat")
  visit <- function() {
    page <- ask(s, "/")
    expect_no_match(page$body, "test-key")
    c(cookie = sub(";.*", "", page$headers$`set-cookie`))
  }
  question <- function(cookie, text) {
    text <- paste0("text=", encodeURIComponent(text))
    ask(s, "/questions", "POST", c(form, cookie), text)
  }
  answer <- function(cookie) {
    events <- ask(s, "/answer", headers = cookie)$body
    expect_match(events, "event: done")
    paste(
      regmatches(events, gregexpr("(?<=data: ).+", events, perl = TRUE))[[1]],
      collapse = ""
    )
  }
  ann <- visit()
  ben <- visit()
  # A model or a visitor can write HTML.
  expect_match(question(ann, "<b>Tea?")$body, "&lt;b&gt;Tea?", fixed = TRUE)
  expect_identical(answer(ann), "You said \"<b>Tea?\". That was question 1.")
  question(ann, "Milk?")
  expect_identical(answer(ann), "You said \"Milk?\". That was question 2.")
  question(ben, "Hi")
  expect_identical(answer(ben), "You said \"Hi\". That was question 1.")
  expect_match(ask(s, "/", headers = ann)$body, "&lt;b&gt;Tea?", fixed = TRUE)
  # Nothing to answer.
  expect_identical(ask(s, "/answer", headers = ann)$status, 204L)
  expect_identical(question(ann, "")$status, 422L)
  expect_identical(ask(s, "/questions", "POST", form, "text=hi")$status, 400L)
})

test_that("llm-chat.R answers others between words, and stops for no one", {
  skip_if_not_installed("coro")
  skip_if_not_installed("basecoat", "0.1.0")
  model <- start_example("llm-fake-model")
  withr::local_envvar(
    DOORBELL_SESSION_KEY = create_session_key(),
    MODEL_URL = local_url("/v1", model$getPort())
  )
  withr::local_options(ellmer_max_tries = 1)
  s <- example_app("llm-chat")
  cookie <- c(
    cookie = sub(";.*", "", ask(s, "/")$headers$`set-cookie`)
  )
  # Two seconds of words.
  text <- paste0("text=", paste(rep("word", 40), collapse = "+"))
  ask(s, "/questions", "POST", c(form, cookie), text)

  received <- ""
  pool <- curl::new_pool()
  handle <- curl::new_handle(httpheader = paste("cookie:", cookie[["cookie"]]))
  curl::curl_fetch_multi(
    local_url("/answer", s$getPort()),
    done = \(r) NULL,
    fail = \(e) NULL,
    pool = pool,
    data = \(bytes, final) received <<- paste0(received, rawToChar(bytes)),
    handle = handle
  )
  run_until(\() {
    curl::multi_run(timeout = 0, pool = pool)
    grepl("event: words", received)
  })
  expect_match(received, "event: words")
  # The answer goes on, so a second question has to wait.
  r <- ask(s, "/questions", "POST", c(form, cookie), "text=More")
  expect_identical(r$status, 409L)
  curl::multi_cancel(handle)
  stopped <- run_until(\() {
    ask(s, "/questions", "POST", c(form, cookie), "text=More")$status == 200L
  })
  expect_true(stopped)
  expect_no_match(received, "event: done")
})

test_that("llm-extract.R turns text into data", {
  model <- start_example("llm-fake-model")
  withr::local_envvar(MODEL_URL = local_url("/v1", model$getPort()))
  s <- example_app("llm-extract")
  text <- c("content-type" = "text/plain")
  r <- ask(s, "/orders", "POST", text, "Three kettles for Ann")
  expect_identical(
    yyjsonr::read_json_str(r$body),
    list(customer = "text", product = "text", quantity = 1L)
  )
  expect_identical(ask(s, "/orders", "POST", json, "{\"a\":1}")$status, 422L)

  withr::local_envvar(MODEL_URL = "http://127.0.0.1:1/v1")
  withr::local_options(ellmer_max_tries = 1)
  expect_message(
    r <- ask(s, "/orders", "POST", text, "Three kettles for Ann"),
    "The model failed"
  )
  expect_identical(r$status, 502L)
})
