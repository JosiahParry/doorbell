skip_if_not_installed("curl")

# Send one message to the endpoint, and return the result or the error.
send_mcp <- function(server, method, params = NULL, headers = NULL) {
  message <- list(jsonrpc = "2.0", id = 1L, method = method)
  message$params <- params
  headers <- c("content-type" = "application/json", headers)
  body <- yyjsonr::write_json_str(message, auto_unbox = TRUE)
  r <- ask(server, "/mcp", "POST", headers, body)
  x <- yyjsonr::read_json_str(r$body, arr_of_objs_to_df = FALSE)
  x$result %||% x$error
}

call_tool <- function(server, name, args = NULL, headers = NULL) {
  params <- list(name = name)
  params$arguments <- args
  r <- send_mcp(server, "tools/call", params, headers)
  c(r$content[[1]], isError = r$isError)
}

test_that("add_mcp() describes the routes with @tool", {
  find_order <- function(req) NULL
  s <- local_app(
    router() |>
      #' Find an order
      #'
      #' It takes a second.
      #' @param id "a1" # The number on the receipt
      #' @query full FALSE
      #' @tool
      route_get("/orders/{id}", find_order) |>
      #' @body list(status = "new", count = 1L)
      #' @tool change-order
      route_patch("/orders", \(req) NULL) |>
      #' @body "some text" # What to print
      #' @tool print
      route_post("/print", \(req) NULL, docs = FALSE) |>
      #' Not a tool
      route_get("/x", \() "x") |>
      add_mcp("Shop", version = "2.0.0")
  )
  r <- send_mcp(s, "initialize")
  expect_identical(r$serverInfo, list(name = "Shop", version = "2.0.0"))
  tools <- send_mcp(s, "tools/list")$tools
  expect_identical(
    vapply(tools, `[[`, "", "name"),
    c("find_order", "change-order", "print")
  )
  x <- tools[[1]]
  expect_identical(x$description, "Find an order\n\nIt takes a second.")
  expect_identical(unlist(x$inputSchema$required), "id")
  id <- x$inputSchema$properties$id
  expect_identical(id$type, "string")
  expect_identical(id$description, "The number on the receipt")
  expect_identical(unlist(id$examples), "a1")
  expect_identical(x$inputSchema$properties$full$type, "boolean")
  expect_true(x$annotations$readOnlyHint)
  x <- tools[[2]]
  expect_named(x$inputSchema$properties, c("status", "count"))
  expect_length(x$inputSchema$required, 0)
  expect_false(x$annotations$readOnlyHint)
  body <- tools[[3]]$inputSchema
  expect_identical(body$properties$body$description, "What to print")
  expect_identical(unlist(body$required), "body")
  # Without add_openapi(), there is no document.
  expect_identical(ask(s, "/openapi.json")$status, 404L)
})

test_that("a tool gets the same request as its route", {
  echo <- function(req) {
    list(
      method = req$method(),
      path = req$path(),
      query_string = req$query_string(),
      id = req$params$id,
      query = req$query,
      body = req$body,
      length = req$body_length() == length(req$body_raw())
    )
  }
  s <- local_app(
    router() |>
      #' @query n 1L
      #' @query on TRUE
      #' @body list(name = "a", rows = data.frame(x = 1L))
      #' @tool
      route_put("/a/{id}/b", echo) |>
      add_mcp("Echo")
  )
  args <- list(
    id = "x y/z",
    n = 100000L,
    on = TRUE,
    name = "\u00e9",
    rows = list(list(x = 1L), list(x = 2L))
  )
  r <- call_tool(s, "echo", args)
  expect_false(r$isError)
  direct <- ask(
    s,
    "/a/x%20y%2Fz/b?n=100000&on=true",
    "PUT",
    c("content-type" = "application/json"),
    "{\"name\":\"\u00e9\",\"rows\":[{\"x\":1},{\"x\":2}]}"
  )
  expect_identical(r$text, direct$body)
  expect_match(r$text, "\"n\":\"100000\"", fixed = TRUE)
})

test_that("a tool converts a path parameter with a type", {
  show <- function(req) {
    list(type = typeof(req$params$id), path = req$path())
  }
  s <- local_app(
    router() |>
      #' @tool
      route_get("/typed/{id:int}", show) |>
      add_mcp("Types")
  )
  schema <- send_mcp(s, "tools/list")$tools[[1]]$inputSchema
  expect_identical(schema$properties$id$type, "integer")
  expect_identical(
    call_tool(s, "show", list(id = 12L))$text,
    "{\"type\":\"integer\",\"path\":\"/typed/12\"}"
  )
  r <- call_tool(s, "show", list(id = 1.5))
  expect_true(r$isError)
  expect_identical(r$text, "The argument `id` must be a whole number.")
})

test_that("a tool runs the layers of its route and of its routers", {
  check <- function(name) {
    force(name)
    \(req) if (is.null(req$header(name))) response(paste("No", name), 401L)
  }
  ran <- 0
  secret <- function() {
    ran <<- ran + 1
    "tulip"
  }
  inner <- router() |>
    #' @tool
    route_get("/secret", secret, layers = list(check("x-inner"))) |>
    #' @tool fixed
    route_get("/fixed", "rose", layers = list(check("x-inner")))
  s <- local_app(
    router() |>
      nest_router("/in", inner, layers = list(check("x-outer"))) |>
      add_mcp("Secrets")
  )
  r <- call_tool(s, "secret")
  expect_true(r$isError)
  expect_identical(r$text, "No x-outer")
  outer <- c(`x-outer` = "a")
  expect_identical(call_tool(s, "secret", headers = outer)$text, "No x-inner")
  expect_identical(call_tool(s, "fixed", headers = outer)$text, "No x-inner")
  expect_identical(ran, 0)
  both <- c(outer, `x-inner` = "a")
  expect_identical(call_tool(s, "secret", headers = both)$text, "tulip")
  expect_identical(call_tool(s, "fixed", headers = both)$text, "rose")
})

test_that("a tool sends text, JSON, images, files and nothing", {
  pixel <- as.raw(c(0x89, 0x50, 0x00, 0xff))
  file <- withr::local_tempfile(lines = "from a file", fileext = ".txt")
  s <- local_app(
    router() |>
      #' @tool fixed
      route_get("/fixed", "caf\u00e9") |>
      #' @tool json
      route_get("/json", \() list(a = 1L)) |>
      #' @tool later
      route_get("/later", \() promises::promise_resolve(list(a = 2L))) |>
      #' @tool image
      route_get("/image", \() response(pixel, content_type = "image/png")) |>
      #' @tool binary
      route_get("/binary", \() pixel) |>
      #' @tool file
      route_get("/file", \() response_file(file)) |>
      #' @tool nothing
      route_get("/nothing", \() NULL) |>
      #' @tool stream
      route_get("/stream", \() stream_response(\(stream) stream$close())) |>
      add_mcp("Values")
  )
  expect_identical(call_tool(s, "fixed")$text, "caf\u00e9")
  expect_identical(ask(s, "/fixed")$body, "caf\u00e9")
  expect_identical(call_tool(s, "json")$text, "{\"a\":1}")
  expect_identical(call_tool(s, "later")$text, "{\"a\":2}")
  r <- call_tool(s, "image")
  expect_identical(r$type, "image")
  expect_identical(r$mimeType, "image/png")
  expect_identical(b64::decode(r$data)[[1]], pixel)
  expect_match(call_tool(s, "binary")$text, "can't send")
  expect_identical(call_tool(s, "file")$text, "from a file")
  r <- send_mcp(s, "tools/call", list(name = "nothing"))
  expect_length(r$content, 0)
  expect_false(r$isError)
  expect_true(call_tool(s, "stream")$isError)
})

test_that("a tool reports errors, but not what R says", {
  fail <- function() stop("the password is tulip")
  fail_later <- function() promises::promise_reject("the password is tulip")
  app <- router() |>
    #' @tool
    route_get("/fail", fail) |>
    #' @tool
    route_get("/later", fail_later) |>
    #' @tool refuse
    route_get("/refuse", \() abort_request(404L, "No such car")) |>
    #' @param id 1L
    #' @tool find
    route_get("/find/{id}", \(req) req$params$id) |>
    add_mcp("Errors")
  s <- local_app(app)
  for (name in c("fail", "fail_later")) {
    expect_message(r <- call_tool(s, name), "tulip")
    expect_true(r$isError)
    expect_identical(r$text, "500 Internal Server Error")
  }
  expect_identical(call_tool(s, "refuse")$text, "No such car")
  expect_identical(call_tool(s, "find", list(id = 7L))$text, "7")
  expect_match(call_tool(s, "find")$text, "`id` must be one value")
  expect_match(call_tool(s, "find", list(id = ""))$text, "must be one value")
  expect_match(call_tool(s, "find", list(x = 1L))$text, "no argument `x`")
  expect_identical(call_tool(s, "nope")$isError, NULL)
  s <- local_app(
    app |> set_error_handler(\(req, error) paste("At", req$path()))
  )
  expect_identical(call_tool(s, "fail")$text, "At /fail")
})

test_that("websites can't call tools without allow_cors()", {
  app <- router() |>
    #' @tool a
    route_get("/a", \() "a") |>
    add_mcp("Sites")
  site <- c("content-type" = "application/json", origin = "https://a.com")
  body <- "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}"
  s <- local_app(app)
  expect_identical(ask(s, "/mcp", "POST", site, body)$status, 403L)
  s <- local_app(app |> allow_cors("https://a.com"))
  expect_identical(ask(s, "/mcp", "POST", site, body)$status, 200L)
  site[["origin"]] <- "https://b.com"
  expect_identical(ask(s, "/mcp", "POST", site, body)$status, 403L)
})

test_that("mistakes in @tool are errors", {
  start <- function(app) add_described_routes(add_mcp(app, "Mistakes"))
  f <- function() "a"
  no_name <- router() |>
    #' @tool
    route_get("/a", \() "a")
  twice <- router() |>
    #' @tool
    route(c("GET", "POST"), "/b", f)
  same_argument <- router() |>
    #' @query id 1L
    #' @tool g
    route_get("/c/{id}", \() "a")
  stream <- router() |>
    #' @tool news
    route_get("/d", event_channel())
  expect_snapshot(error = TRUE, {
    start(no_name)
    start(twice)
    start(same_argument)
    start(stream)
    nest_router(router(), "/a", router() |> add_mcp("A"))
  })
})

test_that("a layer above a tool and add_mcp() runs once per call", {
  seen <- character()
  log <- function(req) {
    seen <<- c(seen, paste(req$method(), req$path()))
    NULL
  }
  add_user <- function(req) {
    req$user <- req$header("x-user")
    if (is.null(req$user)) response("Who?", 401L)
  }
  known_only <- function(req) {
    if (req$user != "ann") abort_request(403L, "Not you")
  }
  same_state <- function(req, state) {
    seen <<- c(seen, state$place)
    NULL
  }
  inner <- router() |>
    add_state(place = "inner") |>
    #' @tool inner
    route_get("/", \(req) paste("inner", req$user))
  s <- local_app(
    router() |>
      add_state(place = "outer") |>
      #' @tool above
      route_get("/above", \() "above") |>
      add_layer(log) |>
      add_layer(add_user) |>
      #' @param id "a"
      #' @tool thing
      route_get("/things/{id}", \(req) paste(req$params$id, req$user)) |>
      add_layer(same_state) |>
      nest_router("/inner", inner) |>
      add_mcp("Once", layers = list(known_only)) |>
      add_layer(\() promises::promise_resolve(NULL)) |>
      #' @tool below
      route_get("/below", \(req) req$user)
  )
  ann <- c(`x-user` = "ann")
  runs <- function(tool, ..., headers = ann) {
    seen <<- character()
    call_tool(s, tool, ..., headers = headers)$text
  }
  expect_identical(runs("thing", list(id = "7")), "7 ann")
  expect_identical(seen, c("GET /things/7", "outer"))
  expect_identical(runs("inner"), "inner ann")
  expect_identical(seen, c("GET /inner", "inner"))
  expect_identical(runs("below"), "ann")
  expect_identical(seen, c("GET /below", "outer"))
  expect_identical(runs("above"), "above")
  expect_identical(seen, c("GET /above", "outer"))

  # What stops at the endpoint is an HTTP response, also for a wrong argument.
  post <- function(body, headers = list()) {
    seen <<- character()
    type <- list(`content-type` = "application/json")
    ask(s, "/mcp", "POST", headers = c(type, headers), body = body)
  }
  call <- '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"thing","arguments":{"%s":"7"}}}'
  for (body in c(
    sprintf(call, c("id", "no")),
    '{"method":"tools/list","id":1}',
    "{"
  )) {
    expect_identical(post(body)$status, 401L)
    expect_length(seen, 1)
  }
  expect_identical(
    post(sprintf(call, "id"), list(`x-user` = "bob"))$status,
    403L
  )
  expect_identical(post("{", as.list(ann))$status, 400L)
  expect_match(post(sprintf(call, "no"), as.list(ann))$body, "no argument `no`")
})
