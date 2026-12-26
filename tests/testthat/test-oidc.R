skip_if_not_installed("curl")
skip_if_not_installed("httr2")
skip_if_not_installed("jose")

key <- openssl::rsa_keygen()
stranger <- openssl::rsa_keygen()

jwk <- function(key, id) {
  c(yyjsonr::read_json_str(jose::write_jwk(key$pubkey)), kid = id)
}

json <- function(x, status = 200L) {
  httr2::response(
    status,
    headers = "Content-Type: application/json",
    body = charToRaw(yyjsonr::write_json_str(x, auto_unbox = TRUE))
  )
}

# A provider that puts `claims` in its next token. `seen` has its requests.
local_provider <- function(..., env = parent.frame()) {
  provider <- new.env()
  provider$claims <- list()
  provider$settings <- list(
    issuer = "https://id.example",
    authorization_endpoint = "https://id.example/authorize",
    token_endpoint = "https://id.example/token",
    jwks_uri = "https://id.example/keys",
    end_session_endpoint = "https://id.example/logout"
  ) |>
    utils::modifyList(list(...))
  provider$keys <- list(jwk(key, "k1"), jwk(stranger, "k0"))
  provider$seen <- list()
  httr2::local_mocked_responses(
    function(req) {
      path <- httr2::url_parse(req$url)$path
      provider$seen[[path]] <- c(provider$seen[[path]], list(req))
      switch(
        path,
        "/.well-known/openid-configuration" = json(provider$settings),
        "/keys" = json(list(keys = provider$keys)),
        "/token" = if (is.null(provider$fail)) {
          claims <- list(
            iss = "https://id.example",
            aud = "app",
            sub = "7",
            name = "Zo\u00eb",
            nonce = "n",
            exp = as.numeric(Sys.time()) + 60
          ) |>
            utils::modifyList(provider$claims)
          # `signer` and `id` choose the key, and are not claims.
          claims[c("signer", "id")] <- NULL
          token <- jose::jwt_encode_sig(
            do.call(jose::jwt_claim, claims),
            provider$claims[["signer"]] %||% key,
            header = list(kid = provider$claims[["id"]] %||% "k1")
          )
          json(list(id_token = token))
        } else {
          json(list(error = provider$fail), 400L)
        }
      )
    },
    env = env
  )
  provider
}

oidc_app <- function(..., env = parent.frame()) {
  router() |>
    add_sessions(key = strrep("k", 32)) |>
    add_oidc(
      issuer = "https://id.example",
      client_id = "app",
      app_url = "https://app.example/",
      ...
    ) |>
    route_get("/", \(req) req$session$user$name %||% "nobody") |>
    route_get("/cart", \() "ok" |> set_session(cart = "tea")) |>
    route_get("/session", \(req) toString(names(req$session))) |>
    local_app(env = env)
}

browse <- function(s, path, jar, method = "GET") {
  force(path)
  r <- ask(s, path, method, list(Cookie = jar$cookie %||% ""))
  if (!is.null(r$headers$`set-cookie`)) {
    jar$cookie <- sub(";.*", "", r$headers$`set-cookie`)
  }
  r
}

# Go to the provider, and return the path of the callback.
start <- function(s, jar, provider, code = "c0de") {
  url <- httr2::url_parse(browse(s, "/sign-in", jar)$headers$location)
  jar$sent <- url$query
  if (is.null(provider$claims$nonce)) {
    provider$claims$nonce <- url$query$nonce
  }
  paste0("/callback?code=", code, "&state=", url$query$state)
}

test_that("people sign in and out", {
  provider <- local_provider()
  s <- oidc_app(after_sign_in = "/session", scopes = "email")
  jar <- new.env()
  browse(s, "/cart", jar)
  path <- start(s, jar, provider)
  expect_identical(jar$sent$scope, "openid email")
  expect_identical(jar$sent$redirect_uri, "https://app.example/callback")
  expect_identical(jar$sent$code_challenge_method, "S256")

  r <- browse(s, path, jar)
  expect_identical(c(r$status, r$headers$location), c("302", "/session"))
  form <- lapply(provider$seen$`/token`[[1]]$body$data, \(x) {
    utils::URLdecode(as.character(x))
  })
  expect_identical(form$code, "c0de")
  # The provider hashes the verifier to compare it.
  hash <- openssl::sha256(charToRaw(form$code_verifier))
  expect_identical(jose::base64url_encode(hash), jar$sent$code_challenge)
  expect_identical(
    browse(s, "/", jar)$body |> `Encoding<-`("UTF-8"),
    "Zo\u00eb"
  )
  # The session keeps what it had, and drops what only the sign-in needed.
  expect_identical(browse(s, "/session", jar)$body, "cart, user, id_token")

  r <- browse(s, "/sign-out", jar, "POST")
  expect_identical(r$status, 303L)
  sent <- httr2::url_parse(r$headers$location)
  expect_identical(sent$path, "/logout")
  expect_identical(sent$query$post_logout_redirect_uri, "https://app.example/")
  expect_identical(browse(s, "/", jar)$body, "nobody")
  expect_identical(browse(s, "/sign-out", jar, "POST")$headers$location, "/")
})

test_that("a callback works once, in the browser that started", {
  provider <- local_provider()
  s <- oidc_app()
  jar <- new.env()
  expect_identical(browse(s, "/callback?code=a", jar)$status, 400L)
  path <- start(s, jar, provider)
  expect_identical(browse(s, path, new.env())$status, 400L)
  expect_identical(browse(s, "/callback?code=a&state=b", jar)$status, 400L)
  expect_length(provider$seen$`/token`, 0)
  expect_identical(browse(s, path, jar)$status, 302L)
  expect_identical(browse(s, path, jar)$status, 400L)
})

test_that("a refusal by the provider signs nobody in", {
  provider <- local_provider()
  s <- oidc_app(after_sign_out = "/bye")
  jar <- new.env()
  path <- start(s, jar, provider)
  r <- browse(s, sub("code=[^&]*", "error=access_denied", path), jar)
  expect_identical(r$headers$location, "/bye")
  path <- start(s, jar, provider)
  expect_message(
    r <- browse(s, sub("code=[^&]*", "error=invalid_scope", path), jar),
    "invalid_scope"
  )
  expect_identical(r$status, 502L)
  # A visitor can't write their own line in the log.
  path <- start(s, jar, provider)
  expect_message(
    browse(s, sub("code=[^&]*", "error=a%0Adoorbell:%20b", path), jar),
    "sign-in: a\\ndoorbell: b",
    fixed = TRUE
  )
  provider$fail <- "invalid_client"
  expect_message(r <- browse(s, path, jar), "invalid_client")
  expect_identical(r$status, 500L)
  expect_identical(browse(s, "/", jar)$body, "nobody")
})

test_that("a wrong ID token signs nobody in", {
  provider <- local_provider()
  s <- oidc_app()
  bad <- list(
    `another issuer` = list(iss = "https://evil.example"),
    `another app` = list(aud = "other"),
    `another app` = list(aud = c("app", "other"), azp = "other"),
    `another sign-in` = list(nonce = "z"),
    `expired` = list(exp = as.numeric(Sys.time()) - 600),
    `signature` = list(signer = stranger),
    `unknown key` = list(id = "k9"),
    `names nobody` = list(sub = NULL),
    `names nobody` = list(sub = "")
  )
  for (i in seq_along(bad)) {
    jar <- new.env()
    provider$claims <- bad[[i]]
    path <- start(s, jar, provider)
    expect_message(r <- browse(s, path, jar), names(bad)[[i]])
    expect_identical(r$status, 500L)
    expect_identical(browse(s, "/", jar)$body, "nobody")
  }
})

test_that("doorbell reads the keys again when the provider has new ones", {
  provider <- local_provider()
  s <- oidc_app()
  for (id in c("k1", "k1", "k2")) {
    provider$keys <- list(jwk(key, id))
    provider$claims <- list(id = id)
    jar <- new.env()
    expect_identical(browse(s, start(s, jar, provider), jar)$status, 302L)
  }
  expect_length(provider$seen$`/keys`, 2)
})

test_that("doorbell forgets keys that make no sense", {
  provider <- local_provider()
  s <- oidc_app()
  good <- provider$keys
  for (keys in list("x", 1:2)) {
    provider$keys <- keys
    jar <- new.env()
    path <- start(s, jar, provider)
    expect_message(r <- browse(s, path, jar), "unknown key")
    expect_identical(r$status, 500L)
  }
  provider$keys <- good
  provider$claims <- list()
  jar <- new.env()
  expect_identical(browse(s, start(s, jar, provider), jar)$status, 302L)
})

test_that("the client secret goes where the provider wants it", {
  provider <- local_provider(
    token_endpoint_auth_methods_supported = list("client_secret_post")
  )
  s <- oidc_app(client_secret = "s3cret")
  jar <- new.env()
  browse(s, start(s, jar, provider), jar)
  sent <- provider$seen$`/token`[[1]]
  expect_identical(as.character(sent$body$data$client_secret), "s3cret")

  provider <- local_provider()
  s <- oidc_app(client_secret = "s3cret")
  jar <- new.env()
  browse(s, start(s, jar, provider), jar)
  sent <- provider$seen$`/token`[[1]]
  expect_null(sent$body$data$client_secret)
  expect_true("Authorization" %in% names(sent$headers))
})

test_that("a provider without a sign-out page works", {
  provider <- local_provider(end_session_endpoint = NULL)
  s <- oidc_app()
  jar <- new.env()
  browse(s, start(s, jar, provider), jar)
  expect_no_match(browse(s, "/session", jar)$body, "id_token")
  expect_identical(browse(s, "/sign-out", jar, "POST")$headers$location, "/")
  expect_identical(browse(s, "/", jar)$body, "nobody")
})

test_that("add_oidc() checks its arguments and the issuer", {
  local_provider(issuer = "https://evil.example")
  expect_error(oidc_app(), "says that it is")
  expect_error(oidc_app(after_sign_in = "x"), "must start with")
})

test_that("a provider that never answers holds up nobody else", {
  s <- local_app(
    router() |>
      route_get("/never", \() promises::promise(\(resolve, reject) NULL)) |>
      route_get("/token", \() "token")
  )
  request <- \(path) httr2::request(local_url(path, s$getPort()))
  got <- list()
  note <- \(name) \(x) got[[name]] <<- x
  ask_provider(request("/never"), 1) |>
    promises::then(note("first"), \(e) note("late")(conditionMessage(e)))
  ask_provider(request("/token")) |>
    promises::then(note("second"))
  run_until(\() !is.null(got$second))
  expect_named(got, "second")
  run_until(\() !is.null(got$late))
  expect_match(got$late, "too long")
})
