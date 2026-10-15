#* @get /hello
function() {
  "hello"
}

#* @get /ticks
#* @sse
function(stream) {
  stream$send("one", event = "tick")
  stream$send("two", event = "tick")
  stream$close()
}

#* @get /cached/<id>
#* @cache 60
function(id) {
  hits <- get0("doorbell_test_hits", envir = .GlobalEnv, ifnotfound = 0) + 1
  assign("doorbell_test_hits", hits, envir = .GlobalEnv)
  paste(id, hits)
}

#* @get /hits
function() {
  get0("doorbell_test_hits", envir = .GlobalEnv, ifnotfound = 0)
}
