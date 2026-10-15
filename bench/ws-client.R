# Round-trip time for sequential WebSocket messages. Usage:
#   Rscript bench/ws-client.R <port> [messages] [bytes]
args <- commandArgs(trailingOnly = TRUE)
port <- as.integer(args[[1]])
n <- if (length(args) >= 2) as.integer(args[[2]]) else 2000L
size <- if (length(args) >= 3) as.integer(args[[3]]) else 64L

payload <- strrep("x", size)
times <- numeric(n)
i <- 0L
sent_at <- 0
done <- FALSE

ws <- websocket::WebSocket$new(
  sprintf("ws://127.0.0.1:%d/", port),
  autoConnect = FALSE
)
send_next <- function() {
  i <<- i + 1L
  sent_at <<- as.numeric(Sys.time())
  ws$send(payload)
}
ws$onOpen(function(event) send_next())
ws$onMessage(function(event) {
  times[i] <<- as.numeric(Sys.time()) - sent_at
  if (i < n) send_next() else done <<- TRUE
})
ws$connect()
start <- as.numeric(Sys.time())
while (!done && as.numeric(Sys.time()) - start < 60) {
  later::run_now(0.01)
}
ws$close()

us <- times[seq_len(i)] * 1e6
cat(sprintf(
  "%d messages of %d bytes: p50 %.0f us, p90 %.0f us, %.0f round trips/s\n",
  i,
  size,
  stats::median(us),
  stats::quantile(us, 0.9),
  i / (as.numeric(Sys.time()) - start)
))
