library(doorbell)

for (file in list.files("../R", full.names = TRUE)) {
  source(file)
}

# Start the app with a new database, and stop it when the test ends.
local_library <- function(env = parent.frame()) {
  db <- connect_db(":memory:")
  server <- serve(create_app(db), port = 0, block = FALSE, open = FALSE)
  withr::defer(
    {
      server$stop()
      DBI::dbDisconnect(db)
    },
    envir = env
  )
  server
}

# The app runs in this process, so R has to answer the request while it waits.
# curl_fetch_multi() returns at once, and run_now() runs the handlers.
ask <- function(server, path, method = "GET", body = NULL) {
  handle <- curl::new_handle(customrequest = method)
  if (!is.null(body)) {
    json <- yyjsonr::write_json_str(body, auto_unbox = TRUE)
    curl::handle_setopt(handle, copypostfields = json)
    curl::handle_setheaders(handle, "content-type" = "application/json")
  }
  result <- NULL
  curl::curl_fetch_multi(
    paste0(server$url(), path),
    done = \(response) result <<- response,
    fail = \(message) stop(message),
    handle = handle
  )
  while (is.null(result)) {
    curl::multi_run(timeout = 0)
    later::run_now(0.01)
  }
  list(
    status = result$status_code,
    body = yyjsonr::read_json_raw(result$content)
  )
}
