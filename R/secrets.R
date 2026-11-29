#' Read and Store Secrets for Automation Scripts
#'
#' `rpa_secret()` returns a password for generated scripts without putting it
#' in the code: it reads the generic credential `name` from Windows Credential
#' Manager and, when there is none, the environment variable `env`.
#'
#' Store a credential once per machine, either with `rpa_secret_set()` or
#' from a command prompt (which prompts for the password without echoing it):
#' `cmdkey /generic:WINRPA_SECRET /user:me /pass`. Credentials are stored for
#' the current Windows user only.
#'
#' @param name Credential target name, e.g. `"WINRPA_SECRET"` or
#'   `"winrpa:portal.example.com"`.
#' @param env Environment variable read when Credential Manager has no
#'   `name` entry. Defaults to `name`.
#' @param required Logical; when `TRUE`, a missing secret is an error rather
#'   than `""`.
#' @param secret The secret text to store.
#' @param user User name stored with the credential (informational).
#' @param session_only Logical; keep the credential only until you sign out
#'   of Windows.
#'
#' @return `rpa_secret()` returns the secret as a string.
#'   `rpa_secret_set()` invisibly returns `TRUE`. `rpa_secret_delete()`
#'   invisibly returns `TRUE` if a credential was removed, `FALSE` if there
#'   was none.
#' @seealso [rpa_flow_emit()] with `secrets = "credential"` emits
#'   `rpa_secret()` calls for recorded password fields.
#' @export
#' @examples
#' Sys.setenv(WINRPA_DEMO_SECRET = "s3cret")
#' rpa_secret("WINRPA_DEMO_SECRET")
#' Sys.unsetenv("WINRPA_DEMO_SECRET")
#' rpa_secret("WINRPA_DEMO_SECRET", required = FALSE)
rpa_secret <- function(name, env = name, required = TRUE) {
  check_scalar_string(name, "name")
  check_scalar_string(env, "env")
  if (!is.logical(required) || length(required) != 1L || is.na(required)) {
    rlang::abort("'required' must be a single non-NA logical value.")
  }
  if (.Platform$OS.type == "windows") {
    cred <- cpp_cred_read(name)
    if (!is.null(cred)) {
      return(cred$secret)
    }
  }
  val <- Sys.getenv(env, unset = "")
  if (nzchar(val)) {
    return(val)
  }
  if (isTRUE(required)) {
    rlang::abort(sprintf(
      paste0(
        "Secret '%s' was not found in Windows Credential Manager or the environment variable %s. ",
        "Store it with rpa_secret_set(\"%s\", ...) or `cmdkey /generic:%s /user:me /pass`."
      ),
      name, env, name, name
    ))
  }
  ""
}

#' @rdname rpa_secret
#' @export
rpa_secret_set <- function(name, secret, user = Sys.getenv("USERNAME", "winrpa"), session_only = FALSE) {
  check_scalar_string(name, "name")
  if (!is.character(secret) || length(secret) != 1L || is.na(secret)) {
    rlang::abort("'secret' must be a single non-NA character string.")
  }
  if (!is.character(user) || length(user) != 1L || is.na(user)) {
    rlang::abort("'user' must be a single character string.")
  }
  if (!is.logical(session_only) || length(session_only) != 1L || is.na(session_only)) {
    rlang::abort("'session_only' must be a single non-NA logical value.")
  }
  if (.Platform$OS.type != "windows") {
    rlang::abort("rpa_secret_set() needs Windows Credential Manager; set an environment variable instead.")
  }
  invisible(cpp_cred_write(name, user, enc2utf8(secret), isTRUE(session_only)))
}

#' @rdname rpa_secret
#' @export
rpa_secret_delete <- function(name) {
  check_scalar_string(name, "name")
  if (.Platform$OS.type != "windows") {
    return(invisible(FALSE))
  }
  invisible(cpp_cred_delete(name))
}
