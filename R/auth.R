#' Login to a BrAPI Server with Username and Password
#'
#' Authenticates using the BrAPI `/token` endpoint and returns an updated
#' connection object with the Bearer token set.
#'
#' @inheritParams brapi_shared_params
#' @param username Character. Your username.
#' @param password Character. Your password.
#'
#' @return A new `brapi_con` object with the token populated.
#'
#' @seealso The "Handling Credentials Safely" section of
#'   `vignette("brapiR2")` for how to keep `username`/`password` out of
#'   your script, using `.Renviron` or the keyring package.
#'
#' @section BrAPI endpoint:
#' `POST /token`. This is not part of the BrAPI v2.1 specification: it is
#' a server extension, implemented by Breedbase and by the BrAPI test
#' server. Servers without it need [brapi_login_oauth2()] or
#' [brapi_set_token()] instead.
#'
#' @examples
#' \donttest{
#' con <- brapi_connection("https://test-server.brapi.org")
#' if (brapi_ping(con)) {
#'   tryCatch({
#'     con <- brapi_login(con, "brapi_reader", "brapi_reader")
#'     con
#'   }, error = function(e) message(conditionMessage(e)))
#' }
#' }
#'
#' @export
brapi_login <- function(con, username, password) {
  validate_con(con)

  body <- list(
    username = username,
    password = password,
    grant_type = "password"
  )

  resp <- brapi_req(con, "token") |>
    req_body_json(body) |>
    req_method("POST") |>
    req_perform()

  brapi_stop_for_status(resp, con)

  result <- resp_body_json(resp)

  token <- result$access_token %||%
    result$result$access_token %||%
    result$metadata$token

  if (is.null(token)) {
    msgs <- brapi_server_message(resp)
    if (length(msgs)) {
      cli_abort(c(
        "Login failed.",
        stats::setNames(msgs, rep("i", length(msgs)))
      ))
    }
    cli_abort("Login failed: no access token returned by the server.")
  }

  con$token <- token
  cli_alert_success("Logged in to {.url {con$base_url}}")
  con
}


#' Login to a BrAPI Server with OAuth 2.0
#'
#' Performs the OAuth 2.0 client-credentials grant: posts the client ID and
#' secret, form-encoded, to the token endpoint and returns an updated
#' connection object with the Bearer token set. Interactive
#' (authorization-code) login is not supported.
#'
#' @inheritParams brapi_shared_params
#' @param client_id Character. OAuth client ID.
#' @param client_secret Character. OAuth client secret.
#' @param authorize_url Deprecated and unused: the client-credentials grant
#'   only needs `access_url`. Supplying it gives a warning.
#' @param access_url Character. The token endpoint URL.
#'
#' @return A new `brapi_con` object with the token populated.
#'
#' @section BrAPI endpoint:
#' None. The token request goes to `access_url`, your identity provider's
#' OAuth 2.0 token endpoint, which is not part of the BrAPI specification.
#'
#' @examples
#' \dontrun{
#' # Needs an OAuth 2.0 token endpoint and client credentials of your own;
#' # the public BrAPI test server has no OAuth server to run this against.
#' con <- brapi_connection("https://my-brapi-server.org")
#' con <- brapi_login_oauth2(
#'   con,
#'   client_id = Sys.getenv("BRAPI_CLIENT_ID"),
#'   client_secret = Sys.getenv("BRAPI_CLIENT_SECRET"),
#'   access_url = "https://auth.my-brapi-server.org/token"
#' )
#' con
#' }
#'
#' @export
brapi_login_oauth2 <- function(con, client_id, client_secret,
                               authorize_url = NULL, access_url) {
  validate_con(con)

  if (!is.null(authorize_url)) {
    cli_warn(c(
      "{.arg authorize_url} is deprecated and has no effect.",
      "i" = "The client-credentials grant only needs {.arg access_url}."
    ))
  }

  # Client credentials grant (non-interactive). RFC 6749 section 4.4 sends
  # the token request form-encoded, not as JSON.
  resp <- request(access_url) |>
    req_headers("User-Agent" = con$user_agent %||% brapi_user_agent()) |>
    req_timeout(con$timeout %||% 120) |>
    req_body_form(
      grant_type    = "client_credentials",
      client_id     = client_id,
      client_secret = client_secret
    ) |>
    req_method("POST") |>
    req_retry(max_tries = 3) |>
    req_perform()

  brapi_stop_for_status(resp, con)

  result <- resp_body_json(resp)

  token <- result$access_token
  if (is.null(token)) {
    cli_abort("OAuth2 login failed: no access token returned.")
  }

  con$token <- token
  cli_alert_success("Authenticated via OAuth2 to {.url {con$base_url}}")
  con
}


#' Manually Set an Authentication Token
#'
#' If you already have a token (e.g. from a web browser session), you can
#' set it directly without going through a login flow.
#'
#' @inheritParams brapi_shared_params
#' @param token Character. The Bearer token string.
#'
#' @return A new `brapi_con` object with the token populated.
#'
#' @seealso The "Handling Credentials Safely" section of
#'   `vignette("brapiR2")` for how to keep `token` out of your script,
#'   using `.Renviron` or the keyring package.
#'
#' @examples
#' con <- brapi_connection("https://test-server.brapi.org")
#' con <- brapi_set_token(con, "my_existing_token")
#'
#' @export
brapi_set_token <- function(con, token) {
  validate_con(con)
  if (!is.character(token) || length(token) != 1) {
    cli_abort("{.arg token} must be a single character string.")
  }
  con$token <- token
  con
}
