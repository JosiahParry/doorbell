# WebSocket echo server, on httpuv or doorbell. Usage:
#   Rscript bench/ws-server.R <httpuv|doorbell> <port>
args <- commandArgs(trailingOnly = TRUE)
ns <- asNamespace(args[[1]])
port <- as.integer(args[[2]])

s <- ns$startServer(
  "127.0.0.1",
  port,
  list(
    call = function(req) list(status = 200L, body = "ok"),
    onWSOpen = function(ws) {
      ws$onMessage(function(binary, message) ws$send(message))
    }
  )
)
ns$service(0)
