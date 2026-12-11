#' Run a Block of Automation as a Logged, Retryable Step
#'
#' Evaluates `expr` in the calling environment, timing it and appending a row
#' to the run log ([rpa_run_log()]). When it fails, `rpa_step()` saves
#' diagnostics to `log_dir` (a PNG screenshot plus the page HTML for a web
#' session, or a BMP screenshot plus a pruned UI Automation tree for a desktop
#' window), retries up to `retries` times, and then stops or skips according
#' to `on_error`. The emergency kill switch ([rpa_enable_killswitch()]) always
#' stops, never retries or skips.
#'
#' [rpa_flow_emit()] wraps every CSV row of a generated loop in `rpa_step()`.
#'
#' @param label Short step label for the log, e.g. `"row 3"`.
#' @param expr Code to run. It is re-evaluated from the start on each retry.
#' @param on_error `"stop"` (signal an error), `"skip"` (warn and return
#'   `NULL`), or `"retry"` (retry `retries` times, then stop).
#' @param retries Extra attempts after a failure. `NULL` means 2 for
#'   `on_error = "retry"` and 0 otherwise.
#' @param retry_wait Seconds to wait between attempts.
#' @param session Web session to capture on failure. By default a
#'   `winrpa_web_session` named `sess` in the calling environment is used.
#' @param window Desktop window to capture on failure. By default a
#'   `winrpa_element` named `win` in the calling environment is used, else
#'   the whole screen.
#' @param screenshot Logical; capture diagnostics on failure.
#' @param log_dir Folder for failure diagnostics. Defaults to
#'   `getOption("winrpa.log_dir")`, else a `winrpa_runs` folder in
#'   [tempdir()]. Page HTML can contain personal data; treat the folder
#'   accordingly. The UI Automation tree is written to
#'   `getOption("winrpa.debug_tree_depth", 12)` levels and
#'   `getOption("winrpa.debug_tree_nodes", 400)` nodes, deep enough to reach
#'   the page inside a WebView2 or Electron window.
#' @param envir Environment `expr` is evaluated in.
#'
#' @return `rpa_step()` returns the value of `expr` invisibly, or `NULL` for
#'   a skipped step. `rpa_run_log()` returns a data.frame with one row per
#'   step: `label`, `status` (`"ok"`, `"skipped"` or `"failed"`), `attempts`,
#'   `started`, `elapsed_sec`, `error`, `screenshot` and `dump`.
#' @export
#' @examples
#' invisible(rpa_run_log(reset = TRUE))
#' rpa_step("ok step", 1 + 1)
#' n <- 0
#' rpa_step("flaky", {
#'   n <- n + 1
#'   if (n < 2) stop("not yet")
#'   "done"
#' }, on_error = "retry", retry_wait = 0, screenshot = FALSE)
#' suppressWarnings(rpa_step("broken", stop("boom"), on_error = "skip", screenshot = FALSE))
#' rpa_run_log()
rpa_step <- function(label,
                     expr,
                     on_error = c("stop", "skip", "retry"),
                     retries = NULL,
                     retry_wait = 1,
                     session = NULL,
                     window = NULL,
                     screenshot = TRUE,
                     log_dir = getOption("winrpa.log_dir"),
                     envir = parent.frame()) {
  label <- as.character(label)
  if (length(label) != 1L || is.na(label) || !nzchar(label)) {
    rlang::abort("'label' must be a single non-empty string.")
  }
  on_error <- match.arg(on_error)
  if (is.null(retries)) {
    retries <- if (identical(on_error, "retry")) 2L else 0L
  }
  if (!is.numeric(retries) || length(retries) != 1L || is.na(retries) || retries < 0) {
    rlang::abort("'retries' must be NULL or a non-negative whole number.")
  }
  check_timeout(retry_wait, "retry_wait")
  if (!is.logical(screenshot) || length(screenshot) != 1L || is.na(screenshot)) {
    rlang::abort("'screenshot' must be a single non-NA logical value.")
  }
  if (is.null(log_dir)) {
    log_dir <- file.path(tempdir(), "winrpa_runs")
  }
  code <- substitute(expr)
  started <- Sys.time()
  attempts <- 0L
  last_err <- NULL
  artifacts <- list(screenshot = NA_character_, dump = NA_character_)

  repeat {
    attempts <- attempts + 1L
    res <- tryCatch(
      list(ok = TRUE, value = eval(code, envir)),
      error = function(e) list(ok = FALSE, error = e)
    )
    if (isTRUE(res$ok)) {
      run_log_append(label, "ok", attempts, started, NA_character_, artifacts)
      return(invisible(res$value))
    }
    last_err <- res$error
    if (isTRUE(screenshot)) {
      artifacts <- step_failure_artifacts(label, attempts, envir, session, window, log_dir)
    }
    if (rpa_abort_triggered() || attempts > retries) {
      break
    }
    Sys.sleep(retry_wait)
  }

  msg <- conditionMessage(last_err)
  if (identical(on_error, "skip") && !rpa_abort_triggered()) {
    run_log_append(label, "skipped", attempts, started, msg, artifacts)
    rlang::warn(sprintf("Step '%s' skipped after %d attempt(s): %s", label, attempts, msg))
    return(invisible(NULL))
  }
  run_log_append(label, "failed", attempts, started, msg, artifacts)
  rlang::abort(
    sprintf("Step '%s' failed after %d attempt(s).", label, attempts),
    parent = last_err
  )
}

#' @rdname rpa_step
#' @param reset Logical; clear the log after returning its current contents.
#' @export
rpa_run_log <- function(reset = FALSE) {
  rows <- .winrpa_env$run_log %||% list()
  out <- if (length(rows) == 0L) {
    data.frame(
      label = character(), status = character(), attempts = integer(),
      started = as.POSIXct(character()), elapsed_sec = numeric(),
      error = character(), screenshot = character(), dump = character(),
      stringsAsFactors = FALSE
    )
  } else {
    do.call(rbind, rows)
  }
  if (isTRUE(reset)) {
    .winrpa_env$run_log <- list()
  }
  out
}

run_log_append <- function(label, status, attempts, started, error, artifacts) {
  row <- data.frame(
    label = label,
    status = status,
    attempts = as.integer(attempts),
    started = started,
    elapsed_sec = round(as.numeric(difftime(Sys.time(), started, units = "secs")), 3),
    error = as.character(error),
    screenshot = as.character(artifacts$screenshot %||% NA_character_),
    dump = as.character(artifacts$dump %||% NA_character_),
    stringsAsFactors = FALSE
  )
  .winrpa_env$run_log <- c(.winrpa_env$run_log %||% list(), list(row))
  invisible(row)
}

step_failure_artifacts <- function(label, attempt, envir, session, window, log_dir) {
  out <- list(screenshot = NA_character_, dump = NA_character_)
  if (is.null(session)) {
    cand <- get0("sess", envir = envir, inherits = TRUE)
    if (inherits(cand, "winrpa_web_session")) session <- cand
  }
  if (is.null(window)) {
    cand <- get0("win", envir = envir, inherits = TRUE)
    if (inherits(cand, "winrpa_element")) window <- cand
  }
  base <- file.path(
    log_dir,
    sprintf("%s_%s_a%d", gsub("[^A-Za-z0-9_-]+", "_", label), format(Sys.time(), "%Y%m%d_%H%M%S"), attempt)
  )
  try(dir.create(log_dir, recursive = TRUE, showWarnings = FALSE), silent = TRUE)

  if (inherits(session, "winrpa_web_session")) {
    shot <- tryCatch(rpa_web_screenshot(session, paste0(base, ".png")), error = function(e) NULL)
    if (!is.null(shot)) out$screenshot <- as.character(shot)
    html <- tryCatch(
      rpa_web_eval(session, "document.documentElement ? document.documentElement.outerHTML : ''"),
      error = function(e) NULL
    )
    if (is.character(html) && length(html) == 1L) {
      path <- paste0(base, ".html")
      ok <- tryCatch({
        writeLines(enc2utf8(html), path, useBytes = TRUE)
        TRUE
      }, error = function(e) FALSE)
      if (ok) out$dump <- path
    }
    return(out)
  }

  if (.Platform$OS.type != "windows" || !rpa_is_interactive_desktop() || rpa_abort_triggered()) {
    return(out)
  }
  shot <- tryCatch(rpa_screenshot(window, path = paste0(base, ".bmp")), error = function(e) NULL)
  if (!is.null(shot)) out$screenshot <- as.character(shot)
  if (inherits(window, "winrpa_element")) {
    tree <- tryCatch(rpa_inspect_tree(window, max_depth = debug_tree_depth(), max_nodes = debug_tree_nodes()), error = function(e) NULL)
    if (!is.null(tree)) {
      path <- paste0(base, "_uia.txt")
      ok <- tryCatch({
        writeLines(utils::capture.output(print(tree)), path, useBytes = TRUE)
        TRUE
      }, error = function(e) FALSE)
      if (ok) out$dump <- path
    }
  }
  out
}
