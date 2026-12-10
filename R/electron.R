#' Launch an Electron App and Drive Its Pages Over CDP
#'
#' Starts an Electron desktop app (VS Code, Slack, Teams classic, many
#' in-house tools) with `--remote-debugging-port`, then attaches to its first
#' window so every `rpa_web_*()` function (CSS/XPath selectors, typing,
#' screenshots, the DOM recorder) works on the app's own HTML. This is far more
#' reliable than UI Automation, which Electron only exposes when started with
#' `--force-renderer-accessibility`.
#'
#' Unlike [rpa_web_launch()], no browser flags are added (`--headless`,
#' `--no-first-run`, a temporary profile), so the app starts with its normal
#' settings and sign-in. Pass `profile` to give it a separate, dedicated
#' profile folder instead.
#'
#' Some apps start through a small launcher that spawns the real app and
#' exits (for example `Update.exe --processStart`); point `exe` at the real
#' app executable. An app that is already running usually forwards the new
#' launch to the existing instance and quits, ignoring the debugging port, so
#' close it first. Some apps refuse or strip the debugging switch; for
#' those, use the desktop functions ([rpa_window()], [rpa_find()]) instead.
#'
#' @param exe Path to the Electron app's executable.
#' @param args Character vector of extra command-line arguments for the app.
#' @param url Optional file or URL for the app to open (passed as a positional
#'   argument; most apps ignore it). `""` passes nothing.
#' @param port Optional remote-debugging port (`NULL` picks a free one).
#' @param timeout Seconds to wait for the app's first window.
#' @param profile Optional dedicated `--user-data-dir` folder (created if
#'   missing). `NULL` (default) keeps the app's own profile.
#' @param dialogs How JavaScript dialogs are answered; see
#'   [rpa_web_dialog_policy()].
#'
#' @return A `"winrpa_web_session"` (with `browser = "electron"`) for use with
#'   the `rpa_web_*()` functions, [rpa_web_window()] and
#'   `rpa_record_start(web = )`. [rpa_web_close()] quits the app.
#' @seealso [rpa_web_tabs()] and [rpa_web_switch_tab()] to move between the app's
#'   windows.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' code <- file.path(Sys.getenv("LOCALAPPDATA"), "Programs", "Microsoft VS Code", "Code.exe")
#' if (file.exists(code)) {
#'   app <- rpa_electron_launch(code, args = "--new-window")
#'   rpa_web_eval(app, "document.title")
#'   rpa_web_close(app)
#' }
rpa_electron_launch <- function(exe,
                                args = character(),
                                url = "",
                                port = NULL,
                                timeout = 30,
                                profile = NULL,
                                dialogs = c("auto", "accept", "dismiss")) {
  dialogs <- match.arg(dialogs)
  check_scalar_string(exe, "exe")
  if (!file.exists(exe) || dir.exists(exe)) {
    rlang::abort(sprintf("Electron executable does not exist: '%s'.", exe))
  }
  if (!is.character(args) || anyNA(args)) {
    rlang::abort("'args' must be a character vector with no NA values.")
  }
  if (!is.character(url) || length(url) != 1L || is.na(url)) {
    rlang::abort("'url' must be a single character string (\"\" for none).")
  }
  if (!is.null(port) && (!is.numeric(port) || length(port) != 1L || is.na(port) || port <= 0)) {
    rlang::abort("'port' must be NULL or a positive integer.")
  }
  if (!is.numeric(timeout) || length(timeout) != 1L || is.na(timeout) || timeout <= 0) {
    rlang::abort("'timeout' must be a positive numeric timeout.")
  }
  profile_dir <- web_validate_profile(profile)

  rpa_session_check(require_interactive = FALSE)
  exe <- normalizePath(exe, winslash = "\\", mustWork = TRUE)
  res <- cpp_cdp_launch(
    exe,
    FALSE,
    url,
    if (is.null(port)) 0L else as.integer(port),
    args,
    as.integer(timeout * 1000),
    profile_dir,
    TRUE
  )
  res$exe <- exe
  res$launch_args <- args
  sess <- structure(res, class = "winrpa_web_session")
  if (!identical(dialogs, "auto")) {
    rpa_web_dialog_policy(sess, dialogs)
  }
  sess
}

# The line a generated script uses to start the session a recording was made
# in: the same Electron app, or a visible browser.
web_launch_line <- function(session = NULL) {
  if (!is.null(session) && identical(session$browser, "electron") && is.character(session$exe)) {
    args <- as.character(session$launch_args %||% character())
    arg_txt <- if (length(args) == 0L) {
      ""
    } else if (length(args) == 1L) {
      sprintf(", args = %s", r_quote_str(args))
    } else {
      sprintf(", args = c(%s)", paste(vapply(args, r_quote_str, character(1L)), collapse = ", "))
    }
    return(sprintf("sess <- rpa_electron_launch(%s%s)", r_quote_str(session$exe), arg_txt))
  }
  if (!is.null(session) && isFALSE(session$owns_browser) && is.numeric(session$port) &&
      length(session$port) == 1L && !is.na(session$port)) {
    host <- as.character(session$host %||% "127.0.0.1")
    host_txt <- if (identical(host, "127.0.0.1")) "" else sprintf(", host = %s", r_quote_str(host))
    return(sprintf("sess <- rpa_web_connect(port = %dL%s)", as.integer(session$port), host_txt))
  }
  "sess <- rpa_web_launch(browser = \"auto\", headless = FALSE)"
}
