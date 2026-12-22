#' Get the Windows Integrity Level of R or of an App
#'
#' Windows runs an app started "as administrator" at a higher integrity level than ordinary
#' apps, and lets no app send input to a window of a higher level (User Interface Privilege
#' Isolation, UIPI). Clicks and keystrokes sent there are dropped, and Windows reports no error
#' to the sender. `rpa_integrity_level()` says which level R or an app runs at, so a script can
#' check before it starts.
#'
#' Every function that sends input or a message ([rpa_click()], [rpa_type()],
#' [rpa_key_chord()], [rpa_set_value()], [rpa_mouse_click()], [rpa_post_click()],
#' [rpa_window_focus()], [rpa_listview_read()] and the others) compares the levels first. When
#' the app's level is higher than R's, nothing is sent and the error has class `winrpa_uipi`,
#' with the app's `pid` and `level` and R's `own_level`.
#'
#' UI Automation can also leave such an app's windows out, so that they are missing from
#' [rpa_windows()]. A search that finds nothing for this reason ends with the same error, which
#' then also has class `winrpa_not_found`: [rpa_window()], [rpa_find()] and [rpa_find_all()] at
#' once, [rpa_wait_window()] and [rpa_wait_find()] after at most 1 s. Only a wait for a window
#' by class name alone goes on until its timeout, as another app's window may have that class.
#'
#' To drive such an app, start R (or RStudio) with "Run as administrator". Windows also has an
#' exemption for assistive technology, `uiAccess`, which only a signed program installed in a
#' protected folder such as Program Files can have; winrpa does not support it.
#'
#' @param target `NULL` for the R session itself, a `winrpa_element` of the app, or a process id.
#'
#' @return `"untrusted"`, `"low"`, `"medium"` (an ordinary app), `"high"` (run as administrator)
#'   or `"system"`; `NA` when Windows does not tell, for example for a process that has ended or
#'   that belongs to another account.
#' @seealso [rpa_launch()], which cannot start a program that needs administrator rights from an
#'   ordinary R session.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' rpa_integrity_level()
#' w <- rpa_windows()
#' if (nrow(w) > 0L) rpa_integrity_level(w$pid[1])
rpa_integrity_level <- function(target = NULL) {
  is_pid <- is.numeric(target) && length(target) == 1L && isTRUE(target > 0)
  if (!is.null(target) && !inherits(target, "winrpa_element") && !is_pid) {
    rlang::abort("'target' must be NULL, a 'winrpa_element' object or a process id.")
  }
  rpa_session_check(require_interactive = FALSE)
  pid <- if (is.null(target)) 0 else if (is_pid) target else cpp_uia_pid(target$ptr)
  if (!is.null(target) && pid == 0) return(NA_character_)
  integrity_name(cpp_process_integrity(as.numeric(pid)))
}

integrity_name <- function(rid) {
  lv <- c("untrusted", "low", "medium", "high", "system")
  lv[pmin(findInterval(rid, c(0, 0x1000, 0x2000, 0x3000, 0x4000)), length(lv))]
}

# NULL, or what is known about process `pid` when UIPI keeps R from it. Never fails.
uipi_block <- function(pid) {
  tryCatch({
    if (length(pid) != 1L || is.na(pid) || pid <= 0) return(NULL)
    app <- cpp_process_integrity(as.numeric(pid))
    own <- cpp_process_integrity(0)
    # An app of another account may keep its level to itself: ask with a harmless message then.
    blocked <- if (is.na(app) || is.na(own)) isTRUE(cpp_message_blocked(as.numeric(pid)) == 1L) else app > own
    if (!blocked) return(NULL)
    list(pid = as.integer(pid), app = process_image(pid),
         level = integrity_name(app), own_level = integrity_name(own))
  }, error = function(e) NULL)
}

uipi_block_of <- function(element) {
  if (is.null(element)) return(NULL)
  uipi_block(tryCatch(cpp_uia_pid(element$ptr), error = function(e) NA_integer_))
}

# The same for a window that UI Automation did not find: it leaves out the main window of an app
# with more rights than R, while Windows' own list has it.
uipi_block_window <- function(title, class_name, pid, regex) {
  pids <- tryCatch(cpp_window_pids(title, class_name, pid, regex), error = function(e) integer())
  for (p in pids) {
    b <- uipi_block(p)
    if (!is.null(b)) return(b)
  }
  NULL
}

abort_uipi <- function(b, what = "nothing was sent to it", class = NULL) {
  app <- if (is.na(b$app)) sprintf("The app (pid %d)", b$pid) else sprintf("%s (pid %d)", b$app, b$pid)
  why <- if (is.na(b$level)) {
    "refuses messages from this R session: it runs as administrator or as another account"
  } else {
    sprintf("runs at %s integrity (as administrator) and this R session at %s", b$level, b$own_level)
  }
  if (identical(b$level, "medium") || identical(b$level, "low")) why <- sub(" (as administrator)", "", why, fixed = TRUE)
  rlang::abort(
    c(sprintf("%s %s, so %s.", app, why, what),
      i = "Windows drops input sent to an app with more rights, without an error.",
      i = "Start R with \"Run as administrator\" to drive it."),
    class = c("winrpa_uipi", class),
    pid = b$pid, level = b$level, own_level = b$own_level
  )
}

abort_uipi_not_found <- function(b, sel) {
  abort_uipi(b, sprintf("UI Automation cannot search it (looked for %s)", format(sel)), "winrpa_not_found")
}

# The checks the action functions call first, by what they aim at.
check_uipi <- function(target) {
  b <- uipi_block_of(target)
  if (!is.null(b)) abort_uipi(b)
  invisible(TRUE)
}

check_uipi_hwnd <- function(hwnd) {
  b <- uipi_block(tryCatch(cpp_hwnd_pid(hwnd), error = function(e) NA_integer_))
  if (!is.null(b)) abort_uipi(b)
  invisible(TRUE)
}

check_uipi_foreground <- function() {
  b <- uipi_block(tryCatch(cpp_foreground_pid(), error = function(e) NA_integer_))
  if (!is.null(b)) abort_uipi(b, "the keys were not sent: its window is in front")
  invisible(TRUE)
}

# `x`, `y`: a screen point, or NULL for where the pointer is.
check_uipi_point <- function(x = NULL, y = NULL) {
  pid <- tryCatch({
    if (is.null(x)) {
      at <- cpp_mouse_position()
      x <- at[[1L]]
      y <- at[[2L]]
    }
    cpp_window_at_point(as.integer(x), as.integer(y))$pid
  }, error = function(e) NA_integer_)
  b <- uipi_block(pid)
  if (!is.null(b)) abort_uipi(b, "the mouse input was not sent: its window is at that point")
  invisible(TRUE)
}

# Typing goes to the window in front, which need not be the target's.
type_keys <- function(text, mode, delay_ms) {
  check_uipi_foreground()
  cpp_type_text(text, mode, as.integer(delay_ms))
}
