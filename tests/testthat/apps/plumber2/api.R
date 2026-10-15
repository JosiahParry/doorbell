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
