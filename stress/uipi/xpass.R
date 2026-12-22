# The ordinary session's half of the UIPI test (see README.md): tries every kind of winrpa
# action on an app that runs as administrator. Each must stop within 5 s with class
# "winrpa_uipi". Then the same input is sent past winrpa's check, to record what Windows does
# with it; elevated_side.R reads back what arrived.
#   Rscript xpass.R <exchange folder> [--control]
suppressPackageStartupMessages(library(winrpa))
root <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))), ".."),
                      winslash = "/")
source(file.path(root, "R", "common.R"), encoding = "UTF-8")
dir <- commandArgs(TRUE)[[1]]
control <- "--control" %in% commandArgs(TRUE)
file <- function(name) file.path(dir, name)
await <- function(name, app, timeout) {
  t0 <- Sys.time()
  while (!file.exists(file(name))) {
    failed <- file(paste0(app, ".failed"))
    if (file.exists(failed)) stop("elevated side: ", paste(readLines(failed, warn = FALSE), collapse = " "), call. = FALSE)
    if (secs(t0) > timeout) stop("no ", name, " after ", timeout, " s", call. = FALSE)
    Sys.sleep(0.1)
  }
  readLines(file(name), warn = FALSE)
}
rows <- list()
try_it <- function(app, stage, what, expr, checked = TRUE) {
  t0 <- Sys.time()
  out <- tryCatch({
    v <- force(expr)
    list(class = "(no error)", text = if (is.atomic(v)) paste(format(v), collapse = " ") else "")
  }, error = function(e) list(
    class = paste(setdiff(class(e), c("simpleError", "rlang_error", "error", "condition")), collapse = "+"),
    text = strsplit(conditionMessage(e), "\n", fixed = TRUE)[[1]][1]))
  row <- data.frame(app = app, stage = stage, what = what, checked = checked, seconds = round(secs(t0), 2),
                    class = if (nzchar(out$class)) out$class else "(unclassed error)", text = substr(out$text, 1, 220))
  rows[[length(rows) + 1L]] <<- row
  cat(sprintf("  %-12s %-6s %-8s %-26s %5.2f s  %-34s %s\n", app, stage, if (checked) "winrpa" else "raw", what,
              row$seconds, row$class, substr(row$text, 1, 110)))
  invisible(out)
}

await("started", "none", 180)
cat("this session:", rpa_integrity_level(), " other session:", readLines(file("started")), "\n")
one_app <- function(app) {
  at <- await(paste0(app, ".login"), app, 90)
  pid <- as.integer(at[1]); field <- as.integer(at[2:3]); ok <- as.integer(at[4:5]); hwnd <- at[6]
  cat(sprintf("%s: pid %d, level %s\n", app, pid, rpa_integrity_level(pid)))
  go <- function(what, expr) try_it(app, "login", what, expr)
  raw <- function(what, expr) try_it(app, "login", what, expr, checked = FALSE)

  go("rpa_window", rpa_window(cis_signin, pid = pid))
  go("rpa_wait_window", rpa_wait_window(cis_signin, pid = pid, timeout = 30))
  w <- tryCatch(rpa_window(cis_signin, pid = pid), error = function(e) NULL)
  cat(sprintf("  window found: %s; elements this session sees in it: %s, the other session: %s\n", !is.null(w),
              if (is.null(w)) "-" else length(tryCatch(rpa_find_all(w), error = function(e) NULL)), at[7]))
  el <- if (is.null(w)) NULL else try_find(w, control_type = "Edit")
  cat("  an Edit is visible to this session:", !is.null(el), "\n")
  if (is.null(el)) el <- w
  if (!is.null(el)) {
    go("rpa_find_all (absent)", rpa_find_all(w, name = "no such element"))
    go("rpa_wait_find (absent)", rpa_wait_find(w, name = "no such element", timeout = if (control) 2 else 30))
    go("rpa_type", rpa_type(el, "x"))
    go("rpa_type secret", rpa_type(el, "x", secret = TRUE))
    go("rpa_set_value", rpa_set_value(el, "x"))
    go("rpa_click mouse", rpa_click(el, method = "mouse"))
    go("rpa_window_focus", rpa_window_focus(w))
    go("rpa_post_text element", rpa_post_text(w, "x"))
  }
  go("rpa_key_chord", rpa_key_chord("end"))
  go("rpa_mouse_click", rpa_mouse_click(field[1], field[2]))
  go("rpa_mouse_drag", rpa_mouse_drag(field[1], field[2], field[1] + 4, field[2]))
  go("rpa_mouse_scroll", rpa_mouse_scroll())
  go("rpa_post_click hwnd", rpa_post_click(hwnd, x = field[1], y = field[2]))
  if (!control) {
    ctx <- cis_ctx(app, file.path(root, "out", app), file.path(root, "out", app, "steps"))
    go("the stress runner's login", cis_login_native(ctx))
  }

  # Past the check. Keys go only to that app's window, clicks only to a point it covers.
  front <- function() stopifnot(winrpa:::cpp_foreground_pid() == pid)
  over <- function(p) stopifnot(winrpa:::cpp_window_at_point(p[1], p[2])$pid == pid)
  if (!is.null(el)) raw("UIA SetValue 'U1'", winrpa:::cpp_uia_set_value(el$ptr, "U1"))
  raw("SendInput keys 'K1'", { front(); winrpa:::cpp_type_text("K1", "unicode", 5L) })
  raw("PostMessage text 'P1'", winrpa:::cpp_post_text(hwnd, "P1"))
  raw("message probe (1 = refused)", winrpa:::cpp_message_blocked(pid))
  raw("SendInput click Log in", { over(ok); winrpa:::cpp_mouse_click(ok[1], ok[2], "left", 1L, TRUE) })
  writeLines("", file(paste0(app, ".login.done")))
  cat("  arrived:", await(paste0(app, ".login.readback"), app, 30), "\n")

  at <- await(paste0(app, ".save"), app, 90)
  go <- function(what, expr) try_it(app, "save", what, expr)
  sv <- save_as_window(pid)
  cat("  Save As dialog visible to this session:", !is.null(sv), "\n")
  if (!is.null(sv)) {
    go("type the file name", rpa_type(file_dialog_parts(sv, attr(sv, "cis_class"))$name, "xpass"))
    if (!control) {
      go("click Save", rpa_click(file_dialog_parts(sv, attr(sv, "cis_class"))$ok(), method = "mouse"))
      go("rpa_window_close", rpa_window_close(sv))
    }
  }
  if (!control) go("rpa_key_chord enter", rpa_key_chord("enter"))
  writeLines("", file(paste0(app, ".save.done")))
  cat("  arrived:", await(paste0(app, ".save.readback"), app, 30), "\n")
}
failed <- character()
for (app in c("win32-admin", "wpf-admin")) {
  tryCatch(one_app(app), error = function(e) {
    cat("  STOPPED:", conditionMessage(e), "\n")
    failed <<- c(failed, app)
    # Lets the other side go on to the next app.
    for (f in c(".login.done", ".save.done")) writeLines("", file(paste0(app, f)))
  })
}
writeLines("", file("xpass.ended"))
r <- do.call(rbind, rows)
utils::write.csv(r, file("xpass.csv"), row.names = FALSE)
k <- r[r$checked, ]
bad <- k[!grepl("winrpa_uipi", k$class) | k$seconds > 5, ]
cat(sprintf("\n%d winrpa actions, %d stopped with winrpa_uipi, slowest %.2f s: %s\n", nrow(k),
            sum(grepl("winrpa_uipi", k$class)), max(k$seconds),
            if (length(failed)) paste("INCOMPLETE,", paste(failed, collapse = " and "), "stopped early") else
              if (control) "control run, none should be stopped" else if (nrow(bad)) "NOT an X-pass" else "X-pass"))
