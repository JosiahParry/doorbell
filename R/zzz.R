.onLoad <- function(libname, pkgname) {
  # Give plumber2 annotation files the `@sse` tag.
  if (isNamespaceLoaded("plumber2")) {
    register_plumber2_tag()
  }
  setHook(packageEvent("plumber2", "onLoad"), register_plumber2_tag)
}
