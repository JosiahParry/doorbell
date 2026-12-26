skip_if_not_installed("curl")
skip_if_not_installed("plumber2")
skip_if_not_installed("callr")

start_plumber2 <- function(port, file) {
  callr::r_bg(
    function(port, file) {
      library(doorbell)
      doorbell::mask_plumber2()
      plumber2::api(file) |>
        plumber2::api_get(
          "/echo",
          doorbell::handle_events(function(stream, query) {
            stream$send(query$x)
            stream$close()
          })
        ) |>
        plumber2::api_get("/slow", function() {
          Sys.sleep(0.05)
          "slow result"
        }) |>
        doorbell::api_cache("GET", "/slow", 60) |>
        doorbell::api_respond("GET", "/health", "ok") |>
        plumber2::api_run(
          port = port,
          block = TRUE,
          showcase = FALSE,
          silent = TRUE
        )
    },
    args = list(port = port, file = file)
  )
}

wait_for <- function(url, tries = 150) {
  for (i in seq_len(tries)) {
    r <- tryCatch(curl::curl_fetch_memory(url), error = function(e) NULL)
    if (!is.null(r)) {
      return(r)
    }
    Sys.sleep(0.1)
  }
  NULL
}

test_that("plumber2 runs on doorbell and streams server-sent events", {
  port <- randomPort()
  proc <- start_plumber2(
    port,
    normalizePath(test_path("apps/plumber2/api.R"))
  )
  on.exit(proc$kill())

  r <- wait_for(local_url("/hello", port))
  if (is.null(r)) {
    fail(paste(proc$read_all_error(), collapse = "\n"))
  }
  expect_equal(r$status_code, 200)
  expect_match(rawToChar(r$content), "hello")

  # The @sse annotation.
  r <- curl::curl_fetch_memory(local_url("/ticks", port))
  expect_equal(r$status_code, 200)
  expect_identical(
    rawToChar(r$content),
    "event: tick\ndata: one\n\nevent: tick\ndata: two\n\n"
  )
  headers <- curl::parse_headers_list(r$headers)
  expect_identical(headers$`content-type`, "text/event-stream")

  # handle_events() with plumber2 handler arguments.
  r <- curl::curl_fetch_memory(local_url("/echo?x=hi", port))
  expect_identical(rawToChar(r$content), "data: hi\n\n")
})

test_that("plumber2 routes can be cached and served from Rust", {
  port <- randomPort()
  proc <- start_plumber2(
    port,
    normalizePath(test_path("apps/plumber2/api.R"))
  )
  on.exit(proc$kill())
  expect_false(is.null(wait_for(local_url("/hello", port))))
  cache_header <- function(r) {
    curl::parse_headers_list(r$headers)$`x-doorbell-cache`
  }

  # The @cache annotation: one plumber2 call per URL.
  r1 <- curl::curl_fetch_memory(local_url("/cached/a", port))
  r2 <- curl::curl_fetch_memory(local_url("/cached/a", port))
  expect_identical(rawToChar(r1$content), rawToChar(r2$content))
  expect_identical(cache_header(r1), "MISS")
  expect_identical(cache_header(r2), "HIT")
  curl::curl_fetch_memory(local_url("/cached/b", port))
  hits <- curl::curl_fetch_memory(local_url("/hits", port))
  expect_match(rawToChar(hits$content), "2")

  # api_cache() in code.
  expect_identical(
    cache_header(curl::curl_fetch_memory(local_url("/slow", port))),
    "MISS"
  )
  r <- curl::curl_fetch_memory(local_url("/slow", port))
  expect_identical(cache_header(r), "HIT")
  expect_match(rawToChar(r$content), "slow result")

  # api_respond(): answered without plumber2.
  r <- curl::curl_fetch_memory(local_url("/health", port))
  expect_identical(rawToChar(r$content), "ok")
})

test_that("plumber2 paths convert to router paths", {
  data <- new.env()
  api <- structure(
    list(
      get_data = \(name) data[[name]],
      set_data = \(name, value) data[[name]] <- value
    ),
    class = "Fire"
  )
  api_respond(api, "GET", "/users/<id>", "ok")
  api_respond(api, "GET", "/users/<id:int>/posts/<post>", "ok")
  api_respond(api, "GET", "/files/*", "ok")
  expect_identical(
    vapply(data$doorbell_routes, `[[`, "", "path"),
    c("/users/{id}", "/users/{id}/posts/{post}", "/files/{*rest}")
  )
})
