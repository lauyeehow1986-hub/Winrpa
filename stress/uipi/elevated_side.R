# The administrator's half of the UIPI test (see README.md). Runs in an R session that was
# started as administrator: starts each admin app, brings it to the front, and waits while the
# ordinary session (xpass.R) tries to drive it. Afterwards it reads back what reached the app.
#   Rscript elevated_side.R <exchange folder> [--control]
# --control: the same script with the ordinary builds from an ordinary session. Nothing is
# blocked then, which shows that the raw input xpass.R sends does arrive where Windows lets it.
suppressPackageStartupMessages(library(winrpa))
root <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))), ".."),
                      winslash = "/")
source(file.path(root, "R", "common.R"), encoding = "UTF-8")
source(file.path(root, "R", "win32.R"), encoding = "UTF-8")
source(file.path(root, "R", "wpf.R"), encoding = "UTF-8")
dir <- commandArgs(TRUE)[[1]]
control <- "--control" %in% commandArgs(TRUE)
say <- function(name, ...) {   # written under another name first, so the reader never sees half a file
  tmp <- file.path(dir, paste0(name, ".tmp"))
  writeLines(as.character(c(...)), tmp)
  file.rename(tmp, file.path(dir, name))
}
await <- function(name, timeout = 240) {
  t0 <- Sys.time()
  while (!file.exists(file.path(dir, name))) {
    if (file.exists(file.path(dir, "xpass.ended"))) stop("the ordinary session ended before ", name)
    if (secs(t0) > timeout) stop("no ", name, " from the ordinary session in ", timeout, " s")
    Sys.sleep(0.1)
  }
}

stopifnot(control || rpa_integrity_level() %in% c("high", "system"))
# Another copy's sign-in window would be taken for this run's.
open_now <- grep("^CardioSys", rpa_windows()$name, value = TRUE)
if (length(open_now)) {
  say("none.failed", paste("close these first:", paste(open_now, collapse = ", ")))
  quit(status = 1)
}
say("started", rpa_integrity_level())
exes <- c(`win32-admin` = "win32/cardiosys-win32-admin.exe",
          `wpf-admin` = "wpf/bin/Admin/net10.0-windows/CardioSysWpfAdmin.exe")
if (control) exes[] <- c("win32/cardiosys-win32.exe", "wpf/bin/Release/net10.0-windows/CardioSysWpf.exe")
centre <- function(e) { i <- info(e); c(round((i$left + i$right) / 2), round((i$top + i$bottom) / 2)) }
for (app in names(exes)) {
  if (file.exists(file.path(dir, "xpass.ended"))) break
  ctx <- cis_ctx(app, file.path(root, "out", app), file.path(root, "out", app, "steps"))
  ad <- if (app == "win32-admin") win32_adapter() else wpf_adapter()
  tryCatch({
    rpa_launch(file.path(root, exes[[app]]), args = c("--chaos", "0", "--fast"))
    w <- rpa_wait_window(cis_signin, timeout = 30)
    ctx$pid <- info(w)$pid
    rpa_window_focus(w)
    eds <- by_top(rpa_find_all(w, control_type = "Edit"))
    rpa_click(eds[[1]], method = "mouse")   # the caret is in the user field, the window in front
    ok <- rpa_find(w, name = "Log in", control_type = "Button")
    hwnd <- info(eds[[1]])$hwnd   # a WPF field has no window of its own: use the form's
    if (is.null(hwnd) || is.na(hwnd) || hwnd %in% c("", "0", "0x0")) hwnd <- info(w)$hwnd
    say(paste0(app, ".login"), ctx$pid, centre(eds[[1]]), centre(ok), hwnd, length(rpa_find_all(w)))
    await(paste0(app, ".login.done"))
    # What reached the app. xpass.R's last act is a click on "Log in" with no password: if it
    # arrived, the app's "wrong user ID" box is up.
    Sys.sleep(1)
    box <- cis_native_dialogs(ctx$pid)
    w <- rpa_window(cis_signin, pid = ctx$pid)   # an error here: the window did not survive
    eds <- by_top(rpa_find_all(w, control_type = "Edit"))
    say(paste0(app, ".login.readback"),
        sprintf("sign-in window still there; user field holds %s; 'Log in' was %s",
                shQuote(rpa_get_value(eds[[1]])), if (nrow(box)) "clicked" else "not clicked"))
    if (nrow(box)) cis_answer_all(ctx)
    rpa_set_value(eds[[1]], "")

    cis_login_native(ctx)
    ctx$proc <- utils::read.csv(file.path(root, "data", "run_list.csv"))$proc_no[1]
    stopifnot(ad$search(ctx, ctx$proc))
    ad$open(ctx)
    ad$tab(ctx, "Reports")
    ad$export(ctx)
    sv <- save_as_window(ctx$pid)
    name_was <- rpa_get_value(file_dialog_parts(sv, attr(sv, "cis_class"))$name)
    say(paste0(app, ".save"), ctx$pid)
    await(paste0(app, ".save.done"))
    sv <- save_as_window(ctx$pid)
    now <- if (is.null(sv)) "(dialog gone)" else rpa_get_value(file_dialog_parts(sv, attr(sv, "cis_class"))$name)
    say(paste0(app, ".save.readback"), sprintf("file name was %s, is %s", shQuote(name_was), shQuote(now)))
  }, error = function(e) {
    say(paste0(app, ".failed"), conditionMessage(e))
  }, finally = if (!is.na(ctx$pid)) try(tools::pskill(ctx$pid), silent = TRUE))
}
say("finished", "")
