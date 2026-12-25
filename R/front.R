# Routes that 'Rust' answers in front of an httpuv-style app. They come from
# the app's `doorbellRoutes` element, which mask_shiny() sets, and from
# api_cache() and friends. The app gets every other request.

front_routes <- function(app) {
  routes <- app_member(app, "doorbellRoutes")
  fire <- tryCatch(
    environment(app_member(app, "call"))$self,
    error = function(e) NULL
  )
  if (inherits(fire, "Fire")) {
    routes <- c(routes, fire$get_data("doorbell_routes"))
  }
  routes
}

build_front_router <- function(routes) {
  if (length(routes) == 0) {
    return(NULL)
  }
  table <- HttpRouter$new()
  max_bytes <- getOption("doorbell.cache_max_bytes", 64 * 1024^2)
  for (r in routes) {
    if (is.null(r$handler)) {
      table$pass(r$method, r$path, r$cache, max_bytes)
    } else if (inherits(r$handler, "SseChannel")) {
      table$channel(r$method, r$path, r$handler)
    } else {
      table$fixed(r$method, r$path, unclass(r$handler))
    }
  }
  table
}

front_route <- function(method, path, handler = NULL, cache = NULL) {
  list(method = toupper(method), path = path, handler = handler, cache = cache)
}
