pipe_app <- list(
  call = function(req) {
    list(
      status = 200L,
      headers = list("Content-Type" = "text/plain"),
      body = paste("pipe", req$PATH_INFO)
    )
  }
)

test_that("pipe servers answer over a Unix domain socket", {
  skip_on_os("windows")
  skip_if_not_installed("curl")
  path <- tempfile("doorbell-", fileext = ".sock")
  s <- startPipeServer(path, NULL, pipe_app)
  on.exit(stopServer(s))
  expect_true(file.exists(path))

  h <- curl::new_handle(unix_socket_path = path)
  r <- fetch("http://localhost/hello", handle = h)
  expect_equal(r$status_code, 200)
  expect_identical(rawToChar(r$content), "pipe /hello")

  stopServer(s)
  on.exit()
  later::run_now(0.2)
  expect_false(file.exists(path))
})

test_that("pipe servers answer over a Windows named pipe", {
  skip_on_os(c("mac", "linux", "solaris"))
  skip_if_not_installed("callr")
  name <- paste0("\\\\.\\pipe\\doorbell-test-", Sys.getpid())
  s <- startPipeServer(name, NULL, pipe_app)
  on.exit(stopServer(s))

  client <- callr::r_bg(
    function(name) {
      con <- file(name, "r+b")
      on.exit(close(con))
      writeBin(
        charToRaw(
          "GET /hello HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n"
        ),
        con
      )
      out <- raw()
      repeat {
        chunk <- readBin(con, "raw", 65536)
        if (length(chunk) == 0) {
          break
        }
        out <- c(out, chunk)
      }
      rawToChar(out)
    },
    args = list(name = name)
  )
  start <- Sys.time()
  while (
    client$is_alive() && difftime(Sys.time(), start, units = "secs") < 10
  ) {
    later::run_now(0.01)
  }
  response <- client$get_result()
  expect_match(response, "^HTTP/1.1 200")
  expect_match(response, "pipe /hello$")
})
