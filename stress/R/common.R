# Shared helpers for the CardioSys stress runner. Only winrpa's public API is used.
# Each app adapter (electron.R, win32.R, pascal.R, wpf.R) supplies login/search/open/tab/export/home
# actions and the checks that prove each one worked; this file supplies everything else:
# launching by shortcut, answering dialogs, Save As, step retries, results and the event-log
# cross-check.

EM <- "—"
cis_titles <- c(
  electron = paste("CardioSys", EM, "Electron"),
  canvas = paste("CardioSys", EM, "Canvas"),
  win32 = paste("CardioSys", EM, "Win32"),
  pascal = paste("CardioSys", EM, "Pascal"),
  delphi = paste("CardioSys", EM, "Pascal"),
  wpf = paste("CardioSys", EM, "WPF"),
  `win32-admin` = paste("CardioSys", EM, "Win32"), `wpf-admin` = paste("CardioSys", EM, "WPF"),
  webview2 = paste("CardioSys", EM, "WebView2"),
  `webview2-uia` = paste("CardioSys", EM, "WebView2"),
  qt = paste("CardioSys", EM, "Qt"),
  `qt-qtdialog` = paste("CardioSys", EM, "Qt"),
  dearpygui = paste("CardioSys", EM, "Dear PyGui"),
  winforms = paste("CardioSys", EM, "WinForms"),
  `winforms-legacy` = paste("CardioSys", EM, "WinForms"),
  `winforms-net10` = paste("CardioSys", EM, "WinForms"),
  `winforms-noscroll` = paste("CardioSys", EM, "WinForms"),
  swing = paste("CardioSys", EM, "Swing"),
  `swing-jab` = paste("CardioSys", EM, "Swing"),
  `swing-jab-off` = paste("CardioSys", EM, "Swing"),
  `wpf-20k` = paste("CardioSys", EM, "WPF"),
  `wpf-20k-group` = paste("CardioSys", EM, "WPF"),
  `wpf-20k-typenames` = paste("CardioSys", EM, "WPF"),
  `wpf-20k-novirt` = paste("CardioSys", EM, "WPF"),
  mshtml = paste("CardioSys", EM, "MSHTML"),
  hta = paste("CardioSys", EM, "HTA"),
  flutter = paste("CardioSys", EM, "Flutter"),
  `flutter-noids` = paste("CardioSys", EM, "Flutter"),
  wx = paste("CardioSys", EM, "wxPython"),
  `wx-grid` = paste("CardioSys", EM, "wxPython"),
  tk86 = paste("CardioSys", EM, "Tkinter"),
  tk90 = paste("CardioSys", EM, "Tkinter"),
  ctk = paste("CardioSys", EM, "CustomTkinter"),
  `tui-conhost` = paste("CardioSys", EM, "Textual"), `tui-wt` = paste("CardioSys", EM, "Textual"),
  `console-conhost` = paste("CardioSys", EM, "Console"), `console-wt` = paste("CardioSys", EM, "Console"),
  pyside = paste("CardioSys", EM, "PySide"),
  `pyside-nonames` = paste("CardioSys", EM, "PySide"),
  `pyside-qtdialog` = paste("CardioSys", EM, "PySide"),
  `pyside-qml` = paste("CardioSys", EM, "PySide QML"),
  `pyside-qml-window` = paste("CardioSys", EM, "PySide QML"),
  `pyside-qml-plain` = paste("CardioSys", EM, "PySide QML"),
  `pyside-qml-bare-a11y` = paste("CardioSys", EM, "PySide QML"),
  `pyside-qml-bare` = paste("CardioSys", EM, "PySide QML"),
  `pyside-web` = paste("CardioSys", EM, "PySide Web"),
  `pyside-web-uia` = paste("CardioSys", EM, "PySide Web"),
  `win32-50k` = paste("CardioSys", EM, "Win32"),
  `win32-50k-x86` = paste("CardioSys", EM, "Win32"),
  `win32-50k-drawn` = paste("CardioSys", EM, "Win32"),
  atl = paste("CardioSys", EM, "ATL"),
  axhost = paste("CardioSys", EM, "AxHost"),
  wpfhost = paste("CardioSys", EM, "WPF host"),
  `wpfhost-net48` = paste("CardioSys", EM, "WPF host"),
  formshost = paste("CardioSys", EM, "WinForms host"),
  `formshost-net48` = paste("CardioSys", EM, "WinForms host"),
  winui = paste("CardioSys", EM, "WinUI"), `winui-unpackaged` = paste("CardioSys", EM, "WinUI"),
  uwp = paste("CardioSys", EM, "UWP"),
  `cefforms-cdp` = paste("CardioSys", EM, "CefSharp WinForms"),
  `cefforms-cdp-a11y` = paste("CardioSys", EM, "CefSharp WinForms"),
  cefforms = paste("CardioSys", EM, "CefSharp WinForms"),
  `cefforms-a11y` = paste("CardioSys", EM, "CefSharp WinForms"),
  `cefwpf-cdp` = paste("CardioSys", EM, "CefSharp WPF"),
  `cefwpf-cdp-a11y` = paste("CardioSys", EM, "CefSharp WPF"),
  cefwpf = paste("CardioSys", EM, "CefSharp WPF"),
  `cefwpf-a11y` = paste("CardioSys", EM, "CefSharp WPF"),
  avalonia = paste("CardioSys", EM, "Avalonia"), `avalonia-noids` = paste("CardioSys", EM, "Avalonia"),
  `avalonia-20k` = paste("CardioSys", EM, "Avalonia"), `avalonia-ecg` = paste("CardioSys", EM, "Avalonia"),
  `uno-skia` = paste("CardioSys", EM, "Uno"), `uno-skia-noids` = paste("CardioSys", EM, "Uno"),
  `uno-skia-20k` = paste("CardioSys", EM, "Uno"), `uno-skia-ecg` = paste("CardioSys", EM, "Uno"),
  `uno-winappsdk` = paste("CardioSys", EM, "Uno"), `uno-winappsdk-20k` = paste("CardioSys", EM, "Uno"),
  maui = paste("CardioSys", EM, "MAUI"), `maui-noids` = paste("CardioSys", EM, "MAUI"), `maui-20k` = paste("CardioSys", EM, "MAUI"),
  `maui-blazor` = paste("CardioSys", EM, "MAUI Blazor"), `maui-blazor-uia` = paste("CardioSys", EM, "MAUI Blazor"),
  tauri = paste("CardioSys", EM, "Tauri"), `tauri-port0` = paste("CardioSys", EM, "Tauri"),
  `tauri-busy` = paste("CardioSys", EM, "Tauri"), `tauri-uia` = paste("CardioSys", EM, "Tauri"),
  wails = paste("CardioSys", EM, "Wails"), `wails-uia` = paste("CardioSys", EM, "Wails"),
  neutralino = paste("CardioSys", EM, "Neutralino"), `neutralino-uia` = paste("CardioSys", EM, "Neutralino"),
  javafx = paste("CardioSys", EM, "JavaFX"),
  twinbasic = paste("CardioSys", EM, "twinBASIC"),
  mfc = paste("CardioSys", EM, "MFC"),
  access = paste("CardioSys", EM, "Access"),
  kivy = paste("CardioSys", EM, "Kivy"),
  gtk3 = paste("CardioSys", EM, "GTK 3"), gtk4 = paste("CardioSys", EM, "GTK 4"),
  `rdp-electron` = paste("CardioSys", EM, "Electron"), `rdp-tk` = paste("CardioSys", EM, "Tkinter"),
  `vnc-electron` = paste("CardioSys", EM, "Electron"), `vnc-tk` = paste("CardioSys", EM, "Tkinter"),
  `novnc-electron` = paste("CardioSys", EM, "Electron"), `novnc-tk` = paste("CardioSys", EM, "Tkinter"),
  `guac-electron` = paste("CardioSys", EM, "Electron"), `guac-tk` = paste("CardioSys", EM, "Tkinter"),
  `tn3270-s3270` = paste("CardioSys", EM, "3270"), `tn3270-wc3270` = paste("CardioSys", EM, "3270"),
  `excel-ui` = "CardioSys.xlsx - Excel", `excel-com` = "CardioSys.xlsx - Excel"
)
cis_signin <- paste("CardioSys", EM, "Sign in")
# File dialogs the runner fills in: the apps' Save As, and Excel's Publish as PDF or XPS.
cis_save_titles <- c("Save report as", "Publish as PDF or XPS")
cis_shortcuts <- c(electron = "CardioSys Electron", canvas = "CardioSys Canvas", win32 = "CardioSys Win32",
                   pascal = "CardioSys Pascal", delphi = "CardioSys Delphi",
                   wpf = "CardioSys WPF", webview2 = "CardioSys WebView2",
                   `webview2-uia` = "CardioSys WebView2 no CDP",
                   qt = "CardioSys Qt", `qt-qtdialog` = "CardioSys Qt dialog",
                   dearpygui = "CardioSys Dear PyGui", winforms = "CardioSys WinForms",
                   `winforms-legacy` = "CardioSys WinForms legacy", `winforms-net10` = "CardioSys WinForms net10",
                   `winforms-noscroll` = "CardioSys WinForms no scroll",
                   swing = "CardioSys Swing no JAB", `swing-jab` = "CardioSys Swing",
                   `swing-jab-off` = "CardioSys Swing no JAB",
                   `wpf-20k` = "CardioSys WPF 20k", `wpf-20k-group` = "CardioSys WPF 20k grouped",
                   `wpf-20k-typenames` = "CardioSys WPF 20k type names",
                   `wpf-20k-novirt` = "CardioSys WPF 20k no virtualization",
                   mshtml = "CardioSys MSHTML", hta = "CardioSys HTA",
                   pyside = "CardioSys PySide", `pyside-nonames` = "CardioSys PySide no names",
                   `pyside-qtdialog` = "CardioSys PySide Qt dialog", `pyside-qml` = "CardioSys PySide QML",
                   `pyside-qml-window` = "CardioSys PySide QML Window", `pyside-qml-plain` = "CardioSys PySide QML plain",
                   `pyside-qml-bare-a11y` = "CardioSys PySide QML bare a11y", `pyside-qml-bare` = "CardioSys PySide QML bare",
                   `pyside-web` = "CardioSys PySide Web", `pyside-web-uia` = "CardioSys PySide Web no CDP",
                   `win32-50k` = "CardioSys Win32 50k", `win32-50k-x86` = "CardioSys Win32 50k x86",
                   `win32-50k-drawn` = "CardioSys Win32 50k drawn",
                   atl = "CardioSys ATL", axhost = "CardioSys AxHost",
                   wpfhost = "CardioSys WPF host", `wpfhost-net48` = "CardioSys WPF host net48",
                   formshost = "CardioSys WinForms host", `formshost-net48` = "CardioSys WinForms host net48",
                   flutter = "CardioSys Flutter", `flutter-noids` = "CardioSys Flutter no ids",
                   wx = "CardioSys wxPython", `wx-grid` = "CardioSys wxPython grid",
                   tk86 = "CardioSys Tkinter 8.6", tk90 = "CardioSys Tkinter 9.0", ctk = "CardioSys CustomTkinter",
                   `cefforms-cdp` = "CardioSys CefSharp WinForms CDP",
                   `cefforms-cdp-a11y` = "CardioSys CefSharp WinForms CDP a11y",
                   cefforms = "CardioSys CefSharp WinForms",
                   `cefforms-a11y` = "CardioSys CefSharp WinForms a11y",
                   `cefwpf-cdp` = "CardioSys CefSharp WPF CDP",
                   `cefwpf-cdp-a11y` = "CardioSys CefSharp WPF CDP a11y",
                   cefwpf = "CardioSys CefSharp WPF",
                   `cefwpf-a11y` = "CardioSys CefSharp WPF a11y")
cis_password <- function() Sys.getenv("CIS_PASSWORD", "Test-1234") # synthetic test account

secs <- function(t0) as.numeric(difftime(Sys.time(), t0, units = "secs"))
info <- function(e) rpa_element_info(e)
on_screen <- function(e) {
  i <- tryCatch(info(e), error = function(err) NULL)
  !is.null(i) && i$right > i$left && i$bottom > i$top
}
try_find <- function(...) tryCatch(rpa_find(...), error = function(e) NULL)
by_top <- function(els) els[order(vapply(els, function(e) info(e)$top, numeric(1)))]

cis_ctx <- function(app, out_dir, log_dir, answer_no_once = FALSE) {
  ctx <- new.env()
  ctx$app <- app
  ctx$kind <- switch(app, delphi = "pascal", `webview2-uia` = "webview2", `qt-qtdialog` = "qt", `winforms-legacy` = , `winforms-net10` = , `winforms-noscroll` = "winforms", `swing-jab` = , `swing-jab-off` = "swing", `wpf-20k` = , `wpf-20k-group` = , `wpf-20k-typenames` = , `wpf-20k-novirt` = , `wpf-admin` = "wpf", `win32-admin` = "win32",
                     `pyside-nonames` = , `pyside-qtdialog` = "pyside",
                     `pyside-qml` = , `pyside-qml-window` = , `pyside-qml-plain` = , `pyside-qml-bare-a11y` = , `pyside-qml-bare` = "pysideqml",
                     `pyside-web` = , `pyside-web-uia` = "pysideweb",
                     `win32-50k` = , `win32-50k-x86` = , `win32-50k-drawn` = "win32",
                     `wpfhost-net48` = "wpfhost", `formshost-net48` = "formshost", `flutter-noids` = "flutter", `wx-grid` = "wx", tk86 = , tk90 = "tk",
                     `tui-conhost` = , `tui-wt` = "tui", `console-conhost` = , `console-wt` = "console", `excel-ui` = , `excel-com` = "excel", `winui-unpackaged` = "winui",
                     `cefforms-cdp` = , `cefforms-cdp-a11y` = , `cefforms-a11y` = "cefforms",
                     `cefwpf-cdp` = , `cefwpf-cdp-a11y` = , `cefwpf-a11y` = "cefwpf",
                     `avalonia-noids` = , `avalonia-20k` = , `avalonia-ecg` = "avalonia",
                     `uno-skia` = , `uno-skia-noids` = , `uno-skia-20k` = , `uno-skia-ecg` = , `uno-winappsdk` = , `uno-winappsdk-20k` = "uno",
                     `maui-noids` = , `maui-20k` = "maui", `maui-blazor-uia` = "maui-blazor",
                     `tauri-port0` = , `tauri-busy` = , `tauri-uia` = "tauri",
                     `wails-uia` = "wails", `neutralino-uia` = "neutralino",
                     `tn3270-s3270` = , `tn3270-wc3270` = "tn3270", app)
  ctx$out_dir <- out_dir
  ctx$log_dir <- log_dir
  ctx$answer_no_once <- answer_no_once
  ctx$no_used <- FALSE
  ctx$retry_now <- FALSE
  ctx$not_found <- FALSE
  ctx$proc <- NA_character_
  ctx$dialogs <- list()
  ctx$pid <- NA_integer_
  ctx
}

# ---- dialogs -------------------------------------------------------------------------------

# Decide the answer for a warning. Default Yes/OK; "Record not filled" is answered No once
# when the runner was started with --answer-no-once, to check the app and runner recover.
cis_choose <- function(ctx, text, buttons) {
  # Only this row's message counts: a late answer to the last row's prompt must not mark
  # this one not found.
  if (grepl("^No procedure found", text) &&
      (!grepl("CP-\\d{4}-\\d{4}", text) || grepl(ctx$proc, text, fixed = TRUE))) ctx$not_found <- TRUE
  want <- if (grepl("^Record not filled", text) && ctx$answer_no_once && !ctx$no_used) {
    ctx$no_used <- TRUE
    ctx$retry_now <- TRUE
    "No"
  } else if ("Yes" %in% buttons) {
    "Yes"
  } else {
    "OK"
  }
  # confirm() in MSHTML has OK and Cancel only: its No is Cancel.
  if (identical(want, "No") && !"No" %in% buttons && "Cancel" %in% buttons) want <- "Cancel"
  if (!want %in% buttons && length(buttons)) want <- buttons[[1]]
  want
}

cis_note_dialog <- function(ctx, kind, text, answer) {
  ctx$dialogs[[length(ctx$dialogs) + 1L]] <- data.frame(
    time = format(Sys.time(), "%H:%M:%OS2"), proc_no = ctx$proc, kind = kind,
    text = text, answer = answer, stringsAsFactors = FALSE
  )
}

# Modal windows that belong to the app: native message boxes, TaskDialogs and the "Confirm
# Save As" replace prompt (#32770), plus Qt's own QMessageBox, which Qt draws itself (UIA class
# "QMessageBox"; it is no #32770). Qt's file dialog asks "replace?" in a QMessageBox captioned
# "Save report as", so that name is only skipped for #32770. The Save As dialog itself is
# handled by cis_save_as(). A sign-in window that is itself a dialog (wxPython's wx.Dialog is a
# #32770) is the login form, not a prompt. Access shows "Printing" (#32770, Cancel only) while
# DoCmd.OutputTo writes a PDF; it closes by itself and is no prompt.
cis_native_dialogs <- function(pid) {
  w <- tryCatch(rpa_windows(), error = function(e) NULL)
  if (is.null(w) || is.na(pid)) return(data.frame())
  w[w$pid == pid & ((w$class_name == "#32770" & !w$name %in% c(cis_save_titles, cis_signin, "Printing")) |
                      w$class_name == "QMessageBox"), , drop = FALSE]
}

# File dialogs: the shell's (#32770, also what Qt shows by default) and Qt's own QFileDialog.
cis_file_dialog_classes <- c("#32770", "QFileDialog")
file_dialog_parts <- function(sv, class_name) {
  if (identical(class_name, "QFileDialog")) {
    list(name = rpa_wait_find(sv, automation_id = "fileNameEdit$", control_type = "Edit", regex = TRUE, timeout = 5),
         ok = function() rpa_find(sv, name = "Save", control_type = "Button", exact = TRUE),
         cancel = function() rpa_find(sv, name = "Cancel", control_type = "Button", exact = TRUE))
  } else {
    list(name = rpa_wait_find(sv, automation_id = "1001", control_type = "Edit", timeout = 5),
         ok = function() rpa_find(sv, automation_id = "1", control_type = "Button"),
         cancel = function() rpa_find(sv, automation_id = "2", control_type = "Button"))
  }
}
save_as_window <- function(pid) {
  w <- save_as_windows(pid)
  if (!nrow(w)) return(NULL)
  el <- tryCatch(rpa_window(w$name[1], class_name = w$class_name[1], pid = pid),
                 error = function(e) NULL)
  if (!is.null(el)) attr(el, "cis_class") <- w$class_name[1]
  el
}

cis_known_prompt <- function(text) {
  grepl(paste(c("No procedure found", "Record not filled", "Unsigned report", "Session (will expire|timed out)",
                "(Invalid|Wrong) user ID or password",
                # Save As replacing the runner's own output file (never a folder)
                "_cath_report\\.pdf'? already exists"), collapse = "|"), text)
}

cis_answer_native <- function(ctx) {
  d <- cis_native_dialogs(ctx$pid)
  if (!nrow(d)) return(FALSE)
  el <- tryCatch(rpa_window(title = d$name[1], class_name = d$class_name[1], pid = ctx$pid),
                 error = function(e) NULL)
  if (is.null(el)) return(FALSE)
  kind <- if (d$class_name[1] == "QMessageBox") "qt" else "native"
  tr <- rpa_inspect_tree(el, max_depth = 4)
  texts <- tr$name[tr$control_type == "Text" & nzchar(tr$name)]
  text <- if (length(texts)) texts[[which.max(nchar(texts))]] else d$name[1]
  buttons <- unique(tr$name[tr$control_type == "Button" & nzchar(tr$name) &
                              !tr$name %in% c("Close", "Minimize", "Maximize")])
  # Only ever answer CardioSys's own prompts. Shell dialogs (folder merge, file in use, ...)
  # run in the app's process too, and a blind "Yes" there changes the user's files.
  all_text <- paste(c(d$name[1], tr$name[nzchar(tr$name)]), collapse = " ")
  if (!cis_known_prompt(all_text)) {
    stop(sprintf("A dialog is still open in the app ('%s': %s); it is not one of CardioSys's prompts, so it was left for a person to answer.",
                 d$name[1], substr(text, 1, 120)), call. = FALSE)
  }
  ans <- cis_choose(ctx, text, buttons)
  btn <- rpa_find(el, name = ans, control_type = "Button", exact = TRUE)
  rpa_click(btn, method = "mouse")
  cis_note_dialog(ctx, kind, text, ans)
  hwnd <- d$hwnd[1]
  tryCatch(rpa_wait_for(function() !hwnd %in% cis_native_dialogs(ctx$pid)$hwnd,
                        timeout = 5, label = "dialog to close"),
           error = function(e) NULL)
  TRUE
}

# .NET's SaveFileDialog (WinForms and WPF) asks "<file> already exists. Do you want to
# replace it?" itself, in a message box captioned with the dialog's own title. So there are
# two #32770 windows called "Save report as", and only one of them is the file dialog. Find
# the one without the File name box (automation id 1001) and answer it.
cis_answer_save_as_prompt <- function(ctx) {
  w <- save_as_windows(ctx$pid)
  if (nrow(w) < 2L) return(FALSE)
  # Reach both windows without searching the desktop tree: a search from the root descends
  # into the app window, which in the no-virtualization WPF build takes a minute or more per
  # call. rpa_window() picks the top owned window (normally the prompt); the hit test at
  # each window's centre finds the other one when it does not.
  cands <- c(list(tryCatch(rpa_window("Save report as", class_name = w$class_name[1], pid = ctx$pid),
                           error = function(e) NULL)),
             lapply(order((w$right - w$left) * (w$bottom - w$top)), function(k) {
               tryCatch(rpa_element_at((w$left[k] + w$right[k]) / 2, (w$top[k] + w$bottom[k]) / 2, "Window"),
                        error = function(e) NULL)
             }))
  for (el in Filter(Negate(is.null), cands)) {
    i <- tryCatch(info(el), error = function(e) NULL)
    if (is.null(i) || !identical(as.numeric(i$pid), as.numeric(ctx$pid)) || !identical(i$name, "Save report as")) next
    tr <- rpa_inspect_tree(el, max_depth = 3)
    if ("1001" %in% tr$automation_id) next
    texts <- tr$name[tr$control_type == "Text" & nzchar(tr$name)]
    if (!length(texts)) next
    text <- texts[[which.max(nchar(texts))]]
    if (!cis_known_prompt(text)) {
      stop(sprintf("A dialog is still open in the app ('Save report as': %s); it is not one of CardioSys's prompts, so it was left for a person to answer.",
                   substr(text, 1, 120)), call. = FALSE)
    }
    buttons <- unique(tr$name[tr$control_type == "Button" & nzchar(tr$name) & tr$name != "Close"])
    ans <- cis_choose(ctx, text, buttons)
    rpa_click(rpa_find(el, name = ans, control_type = "Button", exact = TRUE), method = "mouse")
    cis_note_dialog(ctx, "native", text, ans)
    tryCatch(rpa_wait_for(function() nrow(save_as_windows(ctx$pid)) < 2L, timeout = 5,
                          label = "replace prompt to close"), error = function(e) NULL)
    return(TRUE)
  }
  FALSE
}

cis_answer_all <- function(ctx) {
  n <- 0L
  while (n < 6L) {
    hit <- cis_answer_native(ctx) || cis_answer_save_as_prompt(ctx) ||
      (!is.null(ctx$answer_inpage) && isTRUE(ctx$answer_inpage(ctx)))
    if (!hit) break
    n <- n + 1L
  }
  n
}

# Poll `pred` while answering any dialog the app throws up in the meantime.
cis_until <- function(ctx, pred, timeout = 10, label = "condition") {
  t0 <- Sys.time()
  repeat {
    cis_answer_all(ctx)
    if (isTRUE(ctx$retry_now)) {
      ctx$retry_now <- FALSE
      stop("answered No; repeating the step", call. = FALSE)
    }
    # A lost session (the host gone) is not "not yet": it goes straight up to the runner.
    if (isTRUE(tryCatch(pred(), error = function(e) if (inherits(e, "cis_session_lost")) stop(e) else FALSE))) return(invisible(TRUE))
    if (secs(t0) > timeout) {
      stop(sprintf("timed out after %.0f s waiting for %s", timeout, label), call. = FALSE)
    }
    Sys.sleep(0.1)
  }
}

# One workflow step: answer stray dialogs, act, then wait for proof the step worked. A step
# interrupted by a dialog (or that did not take) is repeated.
cis_step <- function(ctx, label, action, check, timeout = 10, retries = 2L) {
  attempt <- 0L
  run <- function() {
    attempt <<- attempt + 1L
    # A retried step that then passes leaves no error in the run log: print why it was retried.
    withCallingHandlers(attempt_once(), error = function(e) {
      message(sprintf("    %s %s, attempt %d: %s", ctx$proc, label, attempt, conditionMessage(e)))
      # An adapter that reads the screen leaves what OCR read with each failed attempt (F-pass).
      if (!is.null(ctx$on_fail)) try(ctx$on_fail(ctx, sprintf("%s attempt %d", label, attempt)), silent = TRUE)
    })
  }
  attempt_once <- function() {
    answered <- cis_answer_all(ctx)
    # On a retry, the dialog just answered may have been all that held the last attempt up: the
    # app then finishes the step itself (opens Save As, say), and acting again would click
    # behind it. Give it a moment, and act only if the step is still not done.
    if (attempt > 1L && answered > 0L) {
      done <- tryCatch({ cis_until(ctx, check, timeout = 2, label = label); TRUE }, error = function(e) FALSE)
      if (done) return(invisible(TRUE))
    }
    action()
    cis_until(ctx, check, timeout = timeout, label = label)
  }
  rpa_step(
    sprintf("%s %s", ctx$proc, label),
    run(),
    on_error = "retry", retries = retries, retry_wait = 0.3,
    window = ctx$main, session = ctx$web, log_dir = ctx$log_dir
  )
}

# A check that fails outside rpa_step (the F-pass read-back) leaves the same evidence a failed
# step does: the window as captured, and what OCR read in it. Returns the two paths.
cis_evidence <- function(ctx, label, words = NULL) {
  dir.create(ctx$log_dir, recursive = TRUE, showWarnings = FALSE)
  stem <- file.path(ctx$log_dir, sprintf("%s_%s_%s", ctx$proc, gsub("[^A-Za-z0-9]+", "_", label),
                                          format(Sys.time(), "%Y%m%d_%H%M%S")))
  png <- tryCatch(rpa_screenshot(ctx$main, path = paste0(stem, ".bmp")), error = function(e) NA_character_)
  txt <- paste0(stem, "_ocr.txt")
  lines <- if (is.null(words)) character() else attr(words, "lines")
  writeLines(c(sprintf("%s %s: OCR lines", ctx$proc, label), lines), txt, useBytes = TRUE)
  c(screenshot = png, dump = txt)
}

# A run that aborts before the adapter has a window (no app started, sign-in never came up)
# leaves a full-screen capture and the top-level windows, with their processes.
cis_abort_evidence <- function(ctx, message) {
  dir.create(ctx$log_dir, recursive = TRUE, showWarnings = FALSE)
  stem <- file.path(ctx$log_dir, sprintf("%s_run_aborted_%s", ctx$app, format(Sys.time(), "%Y%m%d_%H%M%S")))
  shot <- tryCatch(rpa_screenshot(path = paste0(stem, ".bmp")), error = function(e) NA_character_)
  w <- tryCatch(rpa_windows(), error = function(e) NULL)
  lines <- c(sprintf("%s run aborted: %s", ctx$app, message),
             sprintf("pid %s", format(ctx$pid %||% NA)), "", "top-level windows:")
  if (!is.null(w) && nrow(w))
    lines <- c(lines, sprintf("  %6d  %-28s  %s", w$pid, substr(w$class_name, 1, 28), w$name))
  writeLines(lines, paste0(stem, "_windows.txt"), useBytes = TRUE)
  c(screenshot = shot, dump = paste0(stem, "_windows.txt"))
}

# A main window larger than the screen (1000 x 680 at 175% on a 1920 x 1080 display is about
# 1750 x 1190 pixels) has parts no click can reach: winrpa refuses those clicks with
# winrpa_click_offscreen. Maximized, the window fits. A window that already fits is left alone.
cis_fit_to_screen <- function(m) {
  vd <- rpa_display_metrics()$virtual_desktop
  fits <- function(slack) {
    i <- info(m)
    i$left >= vd$virtual_x - slack && i$top >= vd$virtual_y - slack &&
      i$right <= vd$virtual_x + vd$virtual_w + slack && i$bottom <= vd$virtual_y + vd$virtual_h + slack
  }
  if (fits(0)) return(invisible(FALSE))
  rpa_window_maximize(m)
  # A maximized window's frame overhangs each edge by its border width.
  rpa_wait_for(function() fits(16), timeout = 5, label = "main window to fit the screen")
  invisible(TRUE)
}

# ---- launch and login ----------------------------------------------------------------------

cis_make_shortcuts <- function(root, chaos, seed, fast) {
  ps1 <- normalizePath(file.path(root, "launch", "make_shortcuts.ps1"), winslash = "\\")
  args <- c("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", shQuote(ps1),
            "-Chaos", format(chaos), if (!is.na(seed)) c("-Seed", seed), if (fast) "-Fast")
  out <- system2("powershell", args, stdout = TRUE, stderr = TRUE)
  cat(paste0("  ", out, "\n"), sep = "")
}

# The shortcut's item in the launch folder. Explorer's file list is virtualized: only the items
# scrolled into view are in the UIA tree (about a dozen of the folder's shortcuts), so a plain
# search misses the rest. ItemContainerPattern finds the item, realizes it and scrolls it into
# view; the plain search stays as the fallback for a list without that pattern.
launch_icon <- function(ex, name) {
  list <- NULL
  rpa_wait_for(function() {
    list <<- try_find(ex, name = "Items View", control_type = "List")
    !is.null(list)
  }, timeout = 10, label = "launch folder file list")
  for (v in c(name, paste0(name, ".lnk"))) {
    icon <- tryCatch(rpa_find_item(list, v), error = function(e) NULL)
    if (!is.null(icon) && on_screen(icon)) return(icon)
  }
  rpa_wait_find(ex, name = sprintf("^%s(\\.lnk)?$", name), control_type = "ListItem", regex = TRUE,
                timeout = 10)
}

# Start the app as a user would: open the launch folder in Explorer, double-click the icon.
close_launch_windows <- function() {
  w <- rpa_windows()
  w <- w[w$class_name == "CabinetWClass" & grepl("^launch( - |$)", w$name), , drop = FALSE]
  for (i in seq_len(nrow(w)))
    try(rpa_window_close(rpa_window(w$name[i], class_name = "CabinetWClass", pid = w$pid[i])),
        silent = TRUE)
  if (nrow(w)) Sys.sleep(0.5)
}

cis_launch_shortcut <- function(ctx, root) {
  dir <- normalizePath(file.path(root, "launch"), winslash = "\\")
  # A launch folder window left over from an earlier run would be found first while the new
  # one covers it, so the double-click lands on the wrong window. Close old ones first.
  close_launch_windows()
  rpa_launch("explorer.exe", dir)
  ex <- rpa_wait_window("^launch", class_name = "CabinetWClass", regex = TRUE, timeout = 15)
  rpa_window_focus(ex)
  icon <- launch_icon(ex, cis_shortcuts[[ctx$app]])
  rpa_click(icon, clicks = 2L, method = "mouse")
  ctx$explorer <- ex
}

cis_close_explorer <- function(ctx) {
  if (!is.null(ctx$explorer)) try(rpa_window_close(ctx$explorer), silent = TRUE)
  ctx$explorer <- NULL
}

# Login for the native apps: two edits sorted top-to-bottom (UIA order is not screen order in
# the Pascal build), the password typed as a secret, then wait out the splash.
# AVG/Avast auto-sandbox runs new unsigned exes in a virtual file system. The UI works, but
# saved PDFs and the event log land in the sandbox, so every file check fails. Their window
# classes give it away ("snx:<exe>_{guid}:<class>", border "snxhk_border_mywnd").
cis_check_sandbox <- function(pid) {
  w <- rpa_windows()
  cls <- w$class_name[w$pid == pid]
  if (any(grepl("^snx:|^snxhk_", cls)))
    stop("The app is running inside the antivirus sandbox (window class '",
         grep("^snx", cls, value = TRUE)[1], "'). Files it saves go to a virtual drive. ",
         "Close it and launch again once the antivirus has finished scanning the exe, ",
         "or ask the PC's owner to trust the stress/ build folder.", call. = FALSE)
  invisible(TRUE)
}

cis_login_native <- function(ctx, timeout = 40) {
  w <- rpa_wait_window(cis_signin, timeout = 30)
  ctx$pid <- info(w)$pid
  cis_check_sandbox(ctx$pid)
  cis_close_explorer(ctx)
  rpa_wait_find(w, control_type = "Edit", timeout = 10)   # stops with the reason when there is none
  eds <- by_top(rpa_find_all(w, control_type = "Edit"))
  rpa_type(eds[[1]], "cardio1")
  rpa_type(eds[[2]], cis_password(), secret = TRUE)
  rpa_click(rpa_find(w, name = "Log in", control_type = "Button"), method = "mouse")
  cis_until(ctx, function() {
    m <- tryCatch(rpa_window(cis_titles[[ctx$app]], pid = ctx$pid), error = function(e) NULL)
    if (!is.null(m) && on_screen(m)) ctx$main <- m
    !is.null(ctx$main)
  }, timeout = timeout, label = "main window after splash")
}

# ---- Save As -------------------------------------------------------------------------------

cis_save_as <- function(ctx, path) {
  sv <- NULL
  cis_until(ctx, function() {
    sv <<- save_as_window(ctx$pid)
    !is.null(sv)
  }, timeout = 15, label = "Save As dialog")
  started <- Sys.time()
  parts <- file_dialog_parts(sv, attr(sv, "cis_class"))
  rpa_type(parts$name, normalizePath(path, winslash = "\\", mustWork = FALSE))
  rpa_click(parts$ok(), method = "mouse")
  # The "already exists. Replace it?" prompt (a #32770 owned by the shell dialog, or a
  # QMessageBox from Qt's dialog) is answered by cis_until.
  cis_until(ctx, function() {
    file.exists(path) && file.mtime(path) >= started - 1 && !nrow(save_as_windows(ctx$pid))
  }, timeout = 15, label = "PDF on disk")
}

save_as_windows <- function(pid) {
  w <- tryCatch(rpa_windows(), error = function(e) NULL)
  if (is.null(w) || is.na(pid)) return(data.frame())
  w[w$pid == pid & w$class_name %in% cis_file_dialog_classes & w$name %in% cis_save_titles, , drop = FALSE]
}

# Cancel every Save As the app has open (a failed step can leave more than one).
cis_cancel_save_as <- function(ctx) {
  for (k in 1:3) {
    w <- save_as_windows(ctx$pid)
    if (!nrow(w)) return(invisible(TRUE))
    for (i in seq_len(nrow(w))) {
      sv <- save_as_window(ctx$pid)
      if (!is.null(sv)) try(rpa_click(file_dialog_parts(sv, attr(sv, "cis_class"))$cancel(),
                                      method = "mouse"), silent = TRUE)
      Sys.sleep(0.4)
      try(cis_answer_native(ctx), silent = TRUE)
    }
  }
  invisible(!nrow(save_as_windows(ctx$pid)))
}

# Never type into the app while a file dialog or message box of its own is open. Some UI
# frameworks (WPF) list owned dialogs inside the main window's UIA subtree, so a search box
# found "in the main window" can be the Save As dialog's file list. Typing there renames
# the user's files. Answer what can be answered, cancel Save As, and stop if anything is left.
cis_guard_dialogs <- function(ctx) {
  cis_answer_all(ctx)
  if (nrow(save_as_windows(ctx$pid))) cis_cancel_save_as(ctx)
  left <- rbind(save_as_windows(ctx$pid), cis_native_dialogs(ctx$pid))
  if (nrow(left)) {
    stop(sprintf("A dialog is still open in the app ('%s'); stopping rather than typing into it.",
                 left$name[1]), call. = FALSE)
  }
  invisible(TRUE)
}

# ---- one procedure -------------------------------------------------------------------------

cis_do_one <- function(ctx, ad, proc_no) {
  ctx$proc <- proc_no
  ctx$not_found <- FALSE
  t0 <- Sys.time()
  target <- file.path(ctx$out_dir, paste0(proc_no, "_cath_report.pdf"))
  res <- tryCatch({
    cis_guard_dialogs(ctx)
    found <- ad$search(ctx, proc_no)
    if (!found) {
      list(status = "not_found")
    } else {
      verify <- function(step) if (!is.null(ad$verify)) ad$verify(ctx, step)
      verify("search")
      ad$open(ctx); verify("open")
      for (t in c("Procedure", "Haemodynamics", "Medications", "Reports")) { ad$tab(ctx, t); verify(paste("tab", t)) }
      ad$export(ctx); verify("export")
      # Adapters whose app draws its own file dialog (Swing, Dear PyGui, ...) supply save_as.
      (if (is.null(ad$save_as)) cis_save_as else ad$save_as)(ctx, target); verify("save")
      ad$home(ctx); verify("home")
      list(status = "ok")
    }
  }, error = function(e) {
    # Another app's window over the click point (e.g. a firewall prompt dimming the screen)
    # blocks every later row too, so stop the run and say why instead of failing each row.
    covered <- if (inherits(e, "winrpa_click_covered")) e else
      if (inherits(e$parent, "winrpa_click_covered")) e$parent else NULL
    if (!is.null(covered)) stop(conditionMessage(covered), call. = FALSE)
    # A host or emulator that has gone (a closed TN3270 connection, say) fails every later row
    # the same way: stop the run with the classed error that names the cause.
    lost <- if (inherits(e, "cis_session_lost")) e else if (inherits(e$parent, "cis_session_lost")) e$parent else NULL
    if (!is.null(lost)) stop(lost)
    msgs <- c(conditionMessage(e), if (!is.null(e$parent)) conditionMessage(e$parent))
    stuck <- grep("^A dialog is still open", msgs, value = TRUE)
    if (length(stuck)) stop(stuck[1], call. = FALSE)
    list(status = "failed", error = conditionMessage(e), parent = if (!is.null(e$parent)) conditionMessage(e$parent) else "")
  })
  if (identical(res$status, "failed")) {
    # A failure outside cis_step (e.g. in an adapter's save_as) leaves its evidence here.
    if (!is.null(ctx$on_fail)) try(ctx$on_fail(ctx, "row failed"), silent = TRUE)
    try(cis_cancel_save_as(ctx), silent = TRUE)
    try(cis_answer_all(ctx), silent = TRUE)
    try(ad$home(ctx), silent = TRUE)
  }
  data.frame(
    proc_no = proc_no, status = res$status, seconds = round(secs(t0), 2),
    bytes = if (identical(res$status, "ok")) file.size(target) else NA_real_,
    pdf_ok = identical(res$status, "ok") && identical(readChar(target, 5, useBytes = TRUE), "%PDF-"),
    error = paste(c(res$error, res$parent), collapse = " | "),
    stringsAsFactors = FALSE
  )
}

# ---- event-log cross-check -----------------------------------------------------------------

cis_events <- function(kind, since) {
  # A packaged app logs inside its own package folder; its adapter says where (UWP: LocalState).
  f <- getOption(paste0("cis.events_file.", kind),
                 file.path(Sys.getenv("TEMP"), "cardiosys", paste0(kind, "-events.jsonl")))
  if (!file.exists(f)) return(data.frame())
  ln <- readLines(f, warn = FALSE, encoding = "UTF-8")
  get <- function(key) {
    m <- regmatches(ln, regexec(sprintf('"%s":"([^"]*)"', key), ln))
    vapply(m, function(x) if (length(x) == 2) x[2] else NA_character_, "")
  }
  ev <- data.frame(ts = get("ts"), event = get("event"), proc_no = get("proc_no"),
                   text = get("text"), answer = get("answer"), state = get("state"),
                   cardiologist = get("cardiologist"), from = get("from"), stringsAsFactors = FALSE)
  ts <- as.POSIXct(sub("Z$", "", ev$ts), format = "%Y-%m-%dT%H:%M:%OS", tz = "UTC")
  keep <- !is.na(ts) & ts >= since - 2
  # Builds that share a log kind run back to back: the last save of the previous run can fall
  # inside the 2 s slack, so start at this run's own "start" event when there is one.
  first <- which(keep & ev$event == "start")
  if (length(first)) keep <- keep & seq_along(keep) >= first[1]
  ev[keep, , drop = FALSE]
}

cis_cross_check <- function(results, ev) {
  saved <- table(ev$proc_no[ev$event == "saved"])
  ok <- results[results$status == "ok", ]
  ok_n <- table(ok$proc_no)
  procs <- union(names(saved), names(ok_n))
  data.frame(
    proc_no = procs,
    runner_ok = as.integer(ok_n[procs]) %|na|% 0L,
    app_saved = as.integer(saved[procs]) %|na|% 0L,
    stringsAsFactors = FALSE
  )
}
`%|na|%` <- function(x, y) ifelse(is.na(x), y, x)

# ---- standard-pass verdict -----------------------------------------------------------------
# S-pass (reports/Uncovered Windows app types for winrpa.md): every round ends with all found rows
# ok and only the planted CP-2026-9999 not found, 0 event-log mismatches, every PDF valid, and no
# step needing more than one retry. With n found rows and 0 failures, the 95% upper bound on the
# failure rate is about 3/n (rule of three); S-pass asks for n >= ~100, i.e. 9 rounds.
spass_verdict <- function(res, steps, mismatch, rounds) {
  ok <- res[res$status == "ok", , drop = FALSE]
  clean <- !any(res$status == "failed") && all(res$proc_no[res$status == "not_found"] == "CP-2026-9999") &&
    !nrow(mismatch) && all(ok$pdf_ok) && all(steps$attempts <= 2)
  bound <- sprintf("<%.1f%%", 100 * 3 / max(1, nrow(ok)))
  if (!clean) "fail" else if (nrow(ok) >= 99) paste("pass", bound) else paste("clean", bound)
}
