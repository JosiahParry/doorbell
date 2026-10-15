# A router in front of an httpuv-style app
#
# Apps started with startServer() can hand doorbell routes to serve without
# the app: fixed responses, broadcast event streams, and cached responses
# from the app itself. Requests no route matches go to the app as usual.
#
# Routes come from an optional `doorbellRoutes` element of the app list, and,
# for fiery and plumber2 apps, from the app object's "doorbell_routes" data
# (see api_cache()).

front_routes <- function(app) {
  routes <- c(app_member(app, "doorbellRoutes"), .doorbell$front_extra)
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
    h <- r$handler
    if (inherits(h, "doorbell_fixed")) {
      table$fixed(r$method, r$path, h$status, h$type, h$body)
    } else if (inherits(h, "SseChannel")) {
      table$channel(r$method, r$path, h)
    } else {
      table$pass(r$method, r$path, r$cache, max_bytes)
    }
  }
  table
}

front_route <- function(method, path, handler = NULL, cache = NULL) {
  list(method = toupper(method), path = path, handler = handler, cache = cache)
}
