.onLoad <- function(libname, pkgname) {
  .doorbell$room <- structure(
    # Making a promise schedules a callback, which R's own loop doesn't need.
    later::with_temp_loop(promises::promise_resolve(NULL)),
    class = c("doorbell_room", "promise")
  )
  # Give plumber2 annotation files the `@sse` tag.
  if (isNamespaceLoaded("plumber2")) {
    register_plumber2_tag()
  }
  setHook(packageEvent("plumber2", "onLoad"), register_plumber2_tag)
}

# Without this, a server keeps its port, and nobody can stop it.
.onUnload <- function(libpath) {
  stopAllServers()
}
