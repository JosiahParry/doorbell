#' Sign people in with OpenID Connect
#'
#' `add_oidc()` signs people in with an identity provider, such as Keycloak,
#' Google, or Okta. It adds three routes:
#'
#' * `GET /sign-in` sends the visitor to the provider.
#' * `GET /callback` is where the provider sends the visitor back.
#' * `POST /sign-out` ends the session here and at the provider.
#'
#' `req$session$user` is then a list of claims about the person, such as `sub`,
#' `name`, `email`, and `picture`, or `NULL` for a visitor who hasn't signed in.
#' `sub` is the provider's id for the person, and never changes.
#'
#' `add_oidc()` uses the authorization code flow with PKCE, and checks the
#' provider's signature on every ID token. Requests to the provider don't block R.
#' Install the `httr2` and `jose` packages, and call [add_sessions()] on the same
#' router.
#'
#' The claims and the ID token are stored in the session cookie. Ask for fewer
#' `scopes` if they are too large.
#'
#' @section Register the app:
#' At the provider, allow `{app_url}/callback` as a redirect URL and
#' `{app_url}{after_sign_out}` as a URL to return to after signing out.
#'
#' @inheritParams route
#' @param issuer String. The provider's URL. doorbell reads the provider's
#'   settings from `{issuer}/.well-known/openid-configuration` right away.
#' @param client_id String. The id that the provider gave your app.
#' @param app_url String. The URL of your app, as visitors see it.
#' @param client_secret String. The secret that the provider gave your app, if
#'   any. Read it from an environment variable.
#' @param scopes Character vector. What to ask the provider for.
#' @param after_sign_in,after_sign_out String. The path to go to next.
#' @return The router.
#' @examples
#' \dontrun{
#' signed_in_only <- function(req) {
#'   if (is.null(req$session$user)) redirect("/sign-in")
#' }
#'
#' profile <- function(req) {
#'   paste("Hello,", req$session$user$name)
#' }
#'
#' router() |>
#'   add_sessions() |>
#'   add_oidc(
#'     issuer = "https://accounts.google.com",
#'     client_id = Sys.getenv("GOOGLE_CLIENT_ID"),
#'     client_secret = Sys.getenv("GOOGLE_CLIENT_SECRET"),
#'     app_url = "http://127.0.0.1:8080"
#'   ) |>
#'   route_get("/", profile, layers = list(signed_in_only)) |>
#'   serve(port = 8080)
#' }
#' @export
add_oidc <- function(
  router,
  issuer,
  client_id,
  app_url,
  client_secret = NULL,
  scopes = c("openid", "profile", "email"),
  after_sign_in = "/",
  after_sign_out = "/"
) {
  check_router(router)
  check_string(issuer)
  check_string(client_id)
  check_string(app_url)
  check_string(client_secret, allow_null = TRUE)
  check_character(scopes)
  check_path(after_sign_in)
  check_path(after_sign_out)
  check_installed(c("httr2", "jose"))

  app_url <- sub("/+$", "", app_url)
  callback_url <- sprintf("%s/callback", app_url)
  provider <- httr2::request(issuer) |>
    httr2::req_url_path_append(".well-known/openid-configuration") |>
    httr2::req_timeout(30) |>
    httr2::req_perform() |>
    read_json_response()
  # Otherwise one provider could speak for another.
  if (!identical(sub("/$", "", provider$issuer), sub("/$", "", issuer))) {
    cli::cli_abort(
      "The provider at {.url {issuer}} says that it is {.url {provider$issuer}}."
    )
  }
  keys <- NULL

  router |>
    route_get(
      "/sign-in",
      function() {
        pkce <- httr2::oauth_flow_auth_code_pkce()
        started <- list(
          state = random_key(),
          nonce = random_key(),
          verifier = pkce$verifier
        )
        url <- httr2::url_modify_query(
          provider$authorization_endpoint,
          response_type = "code",
          client_id = client_id,
          redirect_uri = callback_url,
          scope = paste(union("openid", scopes), collapse = " "),
          state = started$state,
          nonce = started$nonce,
          code_challenge = pkce$challenge,
          code_challenge_method = pkce$method
        )
        redirect(url) |> set_session(oidc = started)
      },
      docs = FALSE
    ) |>
    route_get(
      "/callback",
      function(req) {
        started <- req$session$oidc
        # Only the browser that started has this `state`.
        if (is.null(started) || !identical(req$query$state, started$state)) {
          abort_request(400L, "The sign-in expired. Go back and try again.\n")
        }
        error <- req$query$error
        if (identical(error, "access_denied")) {
          return(redirect(after_sign_out) |> set_session(oidc = NULL))
        }
        if (!is_string(req$query$code)) {
          # The visitor can change it, so it can't start a new line in the log.
          message(
            "doorbell: the provider refused a sign-in: ",
            encodeString(error)
          )
          abort_request(502L, "The provider refused the sign-in.\n")
        }

        request <- httr2::request(provider$token_endpoint) |>
          httr2::req_body_form(
            grant_type = "authorization_code",
            code = req$query$code,
            redirect_uri = callback_url,
            client_id = client_id,
            code_verifier = started$verifier
          ) |>
          # The body says what is wrong, such as `invalid_client`.
          httr2::req_error(body = \(resp) httr2::resp_body_string(resp))
        if (!is.null(client_secret)) {
          methods <- unlist(provider$token_endpoint_auth_methods_supported)
          request <- if ("client_secret_post" %in% methods) {
            httr2::req_body_form(request, client_secret = client_secret)
          } else {
            httr2::req_auth_basic(
              request,
              encodeURIComponent(client_id),
              encodeURIComponent(client_secret)
            )
          }
        }

        ask_provider(request) |>
          promises::then(function(response) {
            token <- read_json_response(response)$id_token
            id <- jose::jwt_split(token)$header$kid
            # Providers replace their keys from time to time.
            if (is.null(find_key(keys, id))) {
              httr2::request(provider$jwks_uri) |>
                ask_provider() |>
                promises::then(function(response) {
                  # Anything else would stop every later sign-in.
                  keys <<- Filter(is.list, read_json_response(response)$keys)
                  token
                })
            } else {
              token
            }
          }) |>
          promises::then(function(token) {
            # The claims in an ID token. Anything wrong with it is an error.
            refuse <- function(why) {
              cli::cli_abort("The provider's ID token {why}.", call = NULL)
            }
            key <- find_key(keys, jose::jwt_split(token)$header$kid)
            if (is.null(key)) {
              refuse("has an unknown key")
            }
            # Checks the signature and the expiry, and accepts only public keys.
            claims <- unclass(jose::jwt_decode_sig(token, jose::read_jwk(key)))
            if (is.null(claims$exp)) {
              refuse("never expires")
            }
            if (!identical(claims$iss, provider$issuer)) {
              refuse("has another issuer")
            }
            if (!client_id %in% unlist(claims$aud)) {
              refuse("is for another app")
            }
            if (!is.null(claims$azp) && !identical(claims$azp, client_id)) {
              refuse("is for another app")
            }
            if (!identical(claims$nonce, started$nonce)) {
              refuse("is from another sign-in")
            }
            if (!nzchar(claims[["sub"]] %||% "")) {
              refuse("names nobody")
            }
            redirect(after_sign_in) |>
              set_session(
                user = claims,
                # Only signing out at the provider needs the token.
                id_token = if (!is.null(provider$end_session_endpoint)) token,
                oidc = NULL
              )
          })
      },
      docs = FALSE
    ) |>
    route_post(
      "/sign-out",
      function(req) {
        token <- req$session$id_token
        url <- after_sign_out
        if (!is.null(token)) {
          url <- httr2::url_modify_query(
            provider$end_session_endpoint,
            client_id = client_id,
            id_token_hint = token,
            post_logout_redirect_uri = sprintf("%s%s", app_url, after_sign_out)
          )
        }
        redirect(url, status = 303L) |> clear_session()
      },
      docs = FALSE
    )
}

# In httr2's own pool, one request without an answer holds up all the others, and
# `req_timeout()` doesn't end it.
ask_provider <- function(request, seconds = 30) {
  promises::promise(function(resolve, reject) {
    cancel <- later::later(
      \() reject("The provider took too long to answer."),
      seconds
    )
    httr2::req_perform_promise(request, pool = curl::new_pool()) |>
      promises::finally(cancel) |>
      promises::then(resolve, reject)
  })
}

read_json_response <- function(response) {
  yyjsonr::read_json_raw(
    httr2::resp_body_raw(response),
    arr_of_objs_to_df = FALSE
  )
}

# The provider's key with this id. A provider with one key may leave ids out.
find_key <- function(keys, id) {
  found <- if (is.null(id)) {
    keys
  } else {
    Filter(\(key) identical(key$kid, id), keys)
  }
  if (length(found) == 1) found[[1]]
}
