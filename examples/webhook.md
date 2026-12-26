# webhook.R

Receive a webhook. The sender signs each body with a secret that you share, in the way that GitHub does. A layer refuses a body with a wrong signature.

```r
# Receive a webhook. The sender signs each body with a secret that you share,
# in the way that GitHub does. A layer refuses a body with a wrong signature.
#
#   WEBHOOK_SECRET=tulip \
#     Rscript -e 'source(system.file("examples/webhook.R", package = "doorbell"))'
#
# Sign a body and send it:
#
#   body='{"repository": {"name": "doorbell"}}'
#   signature=$(printf %s "$body" | openssl dgst -sha256 -hmac tulip)
#   curl -i localhost:8080/webhook -d "$body" \
#     -H 'content-type: application/json' \
#     -H "x-hub-signature-256: sha256=${signature##* }"
#
# The packages: install.packages("openssl").

library(doorbell)

options(doorbell.max_body_bytes = 5 * 1024^2)

secret <- Sys.getenv("WEBHOOK_SECRET")
if (secret == "") {
  stop("Set WEBHOOK_SECRET to the secret that you gave the sender.")
}

# Compare every byte, so that the time it takes says nothing about where the
# first difference is.
is_same <- function(a, b) {
  a <- charToRaw(a)
  b <- charToRaw(b)
  length(a) == length(b) && sum(a != b) == 0
}

# The signature is for the exact bytes, so use the raw body.
check_signature <- function(req) {
  expected <- openssl::sha256(req$body_raw(), key = secret)
  expected <- paste0("sha256=", paste(expected, collapse = ""))
  if (!is_same(req$header("x-hub-signature-256") %||% "", expected)) {
    abort_request(401L, list(error = "Wrong signature"))
  }
}

rebuild_site <- function(repository) {
  message("Building the site for ", repository)
}

# Say in the log that a build failed.
try_rebuild <- function(repository) {
  tryCatch(
    rebuild_site(repository),
    error = \(e) message("The build failed: ", conditionMessage(e))
  )
}

# Answer first and work later, because senders give up after a few seconds.
receive_event <- function(req) {
  body <- req$body
  repository <- if (is.list(body)) body$repository$name
  if (!rlang::is_string(repository)) {
    abort_request(422L, list(error = "`repository.name` is missing"))
  }
  later::later(\() try_rebuild(repository))
  response(list(status = "accepted"), status = 202L)
}

app <- router() |>
  route_post("/webhook", receive_event, layers = list(check_signature))

serve(app, port = 8080)
```

