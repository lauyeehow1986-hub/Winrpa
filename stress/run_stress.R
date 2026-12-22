# CardioSys stress runner for winrpa.
#
#   Rscript stress/run_stress.R <electron|canvas|win32|pascal|delphi|wpf|webview2|webview2-uia|qt|qt-qtdialog|dearpygui|winforms|winforms-legacy|winforms-net10|winforms-noscroll|swing|swing-jab|swing-jab-off|mshtml|hta|wpf-20k|wpf-20k-group|wpf-20k-typenames|wpf-20k-novirt|pyside|pyside-nonames|pyside-qtdialog|pyside-qml|pyside-qml-window|pyside-qml-plain|pyside-qml-bare-a11y|pyside-qml-bare|pyside-web|pyside-web-uia|win32-50k|win32-50k-x86|win32-50k-drawn|atl|axhost|wpfhost|wpfhost-net48|formshost|formshost-net48|flutter|flutter-noids|wx|wx-grid|tk86|tk90|ctk|tui-conhost|tui-wt|console-conhost|console-wt|excel-ui|excel-com|winui|winui-unpackaged|uwp|cefforms-cdp|cefforms-cdp-a11y|cefforms|cefforms-a11y|cefwpf-cdp|cefwpf-cdp-a11y|cefwpf|cefwpf-a11y|avalonia|avalonia-noids|avalonia-20k|avalonia-ecg|uno-skia|uno-skia-noids|uno-skia-20k|uno-skia-ecg|uno-winappsdk|uno-winappsdk-20k|maui|maui-noids|maui-20k|maui-blazor|maui-blazor-uia|tauri|tauri-port0|tauri-busy|tauri-uia|wails|wails-uia|neutralino|neutralino-uia|javafx|twinbasic|mfc|access|kivy|gtk3|gtk4|rdp-electron|rdp-tk|vnc-tk|vnc-electron|novnc-tk|novnc-electron|guac-tk|guac-electron|tn3270-s3270|tn3270-wc3270|win32-admin|wpf-admin|all> [rounds] [options]
#
# Options:
#   --chaos <0..1>     chance of a "Session will expire" warning on each tab change/export (0.2)
#   --seed <int>       app random seed (default: app picks one)
#   --fast             0.3 s splash instead of 2-6 s
#   --answer-no-once   answer No to the first "Record not filled" warning, then recover
#   --direct           start the exe directly instead of double-clicking its shortcut
#   --limit <n>        only the first n rows of the run list
#
# For every app it logs in, then for each procedure number in data/run_list.csv: search, open,
# walk the tabs, answer the warnings, Export PDF, Save As into out/<app>/, and go back Home.
# It writes out/<app>/results.csv, dialogs.csv and steps.csv, and cross-checks its own results
# against the app's event log.

suppressPackageStartupMessages(library(winrpa))

file_arg <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- normalizePath(if (length(file_arg)) dirname(file_arg) else "stress", winslash = "/")
for (f in c("common.R", "win32.R", "pascal.R", "electron.R", "canvas.R", "wpf.R", "webview2.R", "qt.R", "dearpygui.R", "winforms.R", "swing.R", "mshtml.R", "pyside.R", "mixed.R", "flutter.R", "wx.R", "tk.R", "tui.R", "excel.R", "winui.R", "cefsharp.R", "uwp.R", "avalonia.R", "uno.R", "maui.R", "tauri.R", "wails.R", "javafx.R", "twinbasic.R", "mfc.R", "access.R", "gtk.R", "rdp.R", "tn3270.R")) source(file.path(root, "R", f))

args <- commandArgs(TRUE)
opt <- function(name, default = NULL) {
  i <- match(name, args)
  if (is.na(i)) default else args[[i + 1L]]
}
flag <- function(name) name %in% args
positional <- args[!startsWith(args, "--") & !args %in% c(opt("--chaos", ""), opt("--seed", ""), opt("--limit", ""), opt("--rounds-min", ""))]
which_app <- if (length(positional) >= 1) positional[[1]] else "win32"
rounds <- if (length(positional) >= 2) as.integer(positional[[2]]) else 1L
chaos <- as.numeric(opt("--chaos", "0.2"))
seed <- as.integer(opt("--seed", NA))
fast <- flag("--fast")
direct <- flag("--direct")
limit <- as.integer(opt("--limit", NA))
# --rounds-min 9: at least 9 rounds (about 100 found rows), enough for the S-pass verdict below.
rounds <- max(rounds, as.integer(opt("--rounds-min", "0")))

apps <- if (which_app == "all") c("win32", "pascal", "electron", "wpf", "webview2", "qt") else which_app
stopifnot(all(apps %in% names(cis_titles)))
run_list <- read.csv(file.path(root, "data", "run_list.csv"), stringsAsFactors = FALSE)$proc_no
if (!is.na(limit)) run_list <- head(run_list, limit)

# Script and switches for each PySide variant (shared with make_shortcuts.ps1, which repeats them).
pyside_args <- function(root, app) {
  script <- if (startsWith(app, "pyside-qml")) "cardiosys_qml.py" else if (startsWith(app, "pyside-web")) "cardiosys_qtweb.py" else "cardiosys_qtwidgets.py"
  c(file.path(root, "pyside", script),
    switch(app, `pyside-nonames` = "--no-names", `pyside-qtdialog` = "--qt-dialog", `pyside-qml-window` = "--window-root",
           `pyside-qml-plain` = c("--no-a11y", "--no-names"), `pyside-qml-bare-a11y` = "--bare",
           `pyside-qml-bare` = c("--bare", "--no-a11y", "--no-names"), `pyside-web` = c("--cdp-port", "9235"), NULL))
}

exe_of <- function(app) switch(app,
  electron = , canvas = file.path(root, "electron/node_modules/electron/dist/electron.exe"),
  win32 = file.path(root, "win32/cardiosys-win32.exe"),
  `win32-admin` = file.path(root, "win32/cardiosys-win32-admin.exe"),
  `wpf-admin` = file.path(root, "wpf/bin/Admin/net10.0-windows/CardioSysWpfAdmin.exe"),
  `win32-50k` = , `win32-50k-drawn` = file.path(root, "win32/build/cardiosys-win32-x64.exe"),
  `win32-50k-x86` = file.path(root, "win32/build/cardiosys-win32-x86.exe"),
  pascal = file.path(root, "pascal/cardiosys-pascal.exe"),
  wpf = , `wpf-20k` = , `wpf-20k-group` = , `wpf-20k-typenames` = , `wpf-20k-novirt` = file.path(root, "wpf/bin/Release/net10.0-windows/CardioSysWpf.exe"),
  webview2 = , `webview2-uia` = file.path(root, "webview2/bin/Release/net10.0-windows/CardioSysWebView2.exe"),
  qt = , `qt-qtdialog` = file.path(root, "qt/build/CardioSysQt.exe"),
  winforms = file.path(root, "winforms/build/net48/CardioSysWinForms.exe"),
  `winforms-legacy` = file.path(root, "winforms/build/net48-legacy/CardioSysWinForms.exe"),
  `winforms-net10` = , `winforms-noscroll` = file.path(root, "winforms/build/net10/CardioSysWinForms.exe"),
  swing = , `swing-jab` = , `swing-jab-off` = file.path(root, "swing/build/CardioSysSwing/CardioSysSwing.exe"),
  mshtml = file.path(root, "mshtml/winforms/bin/Release/net48/CardioSysMshtml.exe"),
  atl = file.path(root, "atl/build/cardiosys-atl.exe"),
  axhost = file.path(root, "axhost/build/CardioSysAxHost.exe"),
  wpfhost = file.path(root, "mixed/wpfhost/bin/Release/net10.0-windows/CardioSysWpfHost.exe"),
  `wpfhost-net48` = file.path(root, "mixed/wpfhost/bin/Release/net48/CardioSysWpfHost.exe"),
  formshost = file.path(root, "mixed/formshost/bin/Release/net10.0-windows/CardioSysFormsHost.exe"),
  `formshost-net48` = file.path(root, "mixed/formshost/bin/Release/net48/CardioSysFormsHost.exe"),
  `winui-unpackaged` = file.path(root, "winui/build/unpackaged/CardioSysWinUI.exe"),
  cefforms = , `cefforms-a11y` = , `cefforms-cdp` = , `cefforms-cdp-a11y` = file.path(root, "cefsharp/forms/bin/Release/net10.0-windows/CardioSysCefForms.exe"),
  cefwpf = , `cefwpf-a11y` = , `cefwpf-cdp` = , `cefwpf-cdp-a11y` = file.path(root, "cefsharp/wpf/bin/Release/net10.0-windows/CardioSysCefWpf.exe"),
  flutter = , `flutter-noids` = file.path(root, "flutter/build/windows/x64/runner/Release/cardiosys_flutter.exe"),
  # Tkinter on Tk 8.6 and Tk 9.0: the same script under two installed Pythons.
  tk86 = Sys.getenv("CIS_PYTHONW_TK86", file.path(Sys.getenv("LOCALAPPDATA"), "Programs/Python/Python312/pythonw.exe")),
  tk90 = Sys.getenv("CIS_PYTHONW_TK90", "C:/Python314/pythonw.exe"),
  twinbasic = twinbasic_exe(root),
  mfc = mfc_exe(root),
  access = access_db(root),
  kivy = Sys.getenv("CIS_PYTHONW_KIVY", file.path(Sys.getenv("USERPROFILE"), "winrpa-tools/kivy-venv/Scripts/pythonw.exe")),
  gtk3 = , gtk4 = Sys.getenv("CIS_PYTHONW_GTK", file.path(Sys.getenv("USERPROFILE"), "msys64/ucrt64/bin/pythonw.exe")),
  hta = file.path(Sys.getenv("SystemRoot", "C:/Windows"), "System32", "mshta.exe"),
  dearpygui = , wx = , `wx-grid` = , ctk = , pyside = , `pyside-nonames` = , `pyside-qtdialog` = , `pyside-qml` = , `pyside-qml-window` = ,
  `pyside-qml-plain` = , `pyside-qml-bare-a11y` = , `pyside-qml-bare` = , `pyside-web` = , `pyside-web-uia` =
    Sys.getenv("CIS_PYTHONW", file.path(Sys.getenv("USERPROFILE"), "winrpa-tools/pygui/Scripts/pythonw.exe")),
  delphi = Filter(file.exists, file.path(root, "pascal", c("Win32/Release", "Win32/Debug", "Win64/Release", "Win64/Debug", "."), "CardioSysDelphi.exe"))[1]
)

if (!direct && any(endsWith(apps, "-admin"))) {
  # Explorer would ask for administrator rights on Windows' secure desktop, which no script can
  # answer. From an R session that runs as administrator the app starts without a question.
  stop("win32-admin and wpf-admin need --direct and an R session that runs as administrator (see stress/uipi/README.md).")
}
if (!direct) {
  cat("Writing shortcuts\n")
  cis_make_shortcuts(root, chaos, seed, fast)
}

summary_rows <- list()
for (app in apps) {
  if (nrow(rpa_windows()[grepl("^CardioSys", rpa_windows()$name), , drop = FALSE])) {
    stop("A CardioSys window is already open; close it first so the runner can tell apps apart.")
  }
  out_dir <- file.path(root, "out", app)
  log_dir <- file.path(out_dir, "steps")
  dir.create(log_dir, recursive = TRUE, showWarnings = FALSE)
  ctx <- cis_ctx(app, out_dir, log_dir, answer_no_once = flag("--answer-no-once"))
  ctx$run_first <- run_list[1]
  ctx$opts <- list(chaos = chaos, seed = seed, fast = fast)
  ad <- switch(app, electron = electron_adapter(), canvas = canvas_adapter(root), win32 = , `win32-admin` = win32_adapter(),
               `win32-50k` = , `win32-50k-x86` = win32_50k_adapter(root), `win32-50k-drawn` = win32_50k_adapter(root, drawn = TRUE), pascal = , delphi = pascal_adapter(), wpf = , `wpf-admin` = wpf_adapter(),
               `wpf-20k` = , `wpf-20k-group` = wpf20k_adapter(route = "item"), `wpf-20k-typenames` = wpf20k_adapter(route = "row"),
               `wpf-20k-novirt` = wpf20k_adapter(route = "row", held = "cell", read = FALSE, points = TRUE),
               webview2 = electron_adapter(port = 9234L), `webview2-uia` = webview2_uia_adapter(), qt = , `qt-qtdialog` = qt_adapter(), dearpygui = dpg_adapter(root), kivy = dpg_adapter(root, "kivy"),
               gtk3 = gtk_adapter(root, 3L), gtk4 = gtk_adapter(root, 4L),
               winforms = , `winforms-legacy` = , `winforms-net10` = , `winforms-noscroll` = winforms_adapter(root, cells = app %in% c("winforms-net10", "winforms-noscroll")),
               swing = swing_adapter(root), `swing-jab` = , `swing-jab-off` = swing_jab_adapter(root),
               axhost = axhost_adapter(root),
               wpfhost = , `wpfhost-net48` = mixed_adapter(root, "wpf"),
               formshost = , `formshost-net48` = mixed_adapter(root, "forms"),
               flutter = flutter_adapter(), `flutter-noids` = flutter_adapter(ids = FALSE),
               wx = wx_adapter(root), `wx-grid` = wx_adapter(root, grid = TRUE),
               tk86 = , tk90 = tk_adapter(root), ctk = tk_adapter(root, ctk = TRUE),
               `tui-conhost` = tui_adapter(root, "tui", "conhost"), `tui-wt` = tui_adapter(root, "tui", "wt"),
               `console-conhost` = tui_adapter(root, "console", "conhost"), `console-wt` = tui_adapter(root, "console", "wt"),
               `excel-ui` = excel_adapter(root, "ui"), `excel-com` = excel_adapter(root, "com"),
               uwp = uwp_adapter(root),
               winui = winui_adapter(root), `winui-unpackaged` = winui_adapter(root, packaged = FALSE),
               cefforms = , `cefforms-a11y` = , `cefforms-cdp` = , `cefforms-cdp-a11y` = cef_adapter(root, "forms"),
               cefwpf = , `cefwpf-a11y` = , `cefwpf-cdp` = , `cefwpf-cdp-a11y` = cef_adapter(root, "wpf"),
               avalonia = avalonia_adapter(root), `avalonia-noids` = avalonia_adapter(root, ids = FALSE),
               `avalonia-20k` = avalonia_adapter(root, rows = TRUE), `avalonia-ecg` = avalonia_adapter(root, ecg = TRUE),
               `uno-skia` = uno_adapter(root, "skia"), `uno-skia-noids` = uno_adapter(root, "skia", ids = FALSE),
               `uno-skia-20k` = uno_adapter(root, "skia", rows = TRUE), `uno-skia-ecg` = uno_adapter(root, "skia", ecg = TRUE),
               `uno-winappsdk` = uno_adapter(root, "winappsdk"), `uno-winappsdk-20k` = uno_adapter(root, "winappsdk", rows = TRUE),
               maui = maui_adapter(root), `maui-noids` = maui_adapter(root, ids = FALSE), `maui-20k` = maui_adapter(root, rows = TRUE),
               `maui-blazor` = maui_blazor_adapter(root), `maui-blazor-uia` = maui_blazor_adapter(root, cdp = FALSE),
               tauri = tauri_adapter(root), `tauri-port0` = tauri_adapter(root, "port0"),
               `tauri-busy` = tauri_adapter(root, "busy"), `tauri-uia` = tauri_adapter(root, "uia"),
               wails = webhost_adapter(root, "wails"), `wails-uia` = webhost_adapter(root, "wails", cdp = FALSE),
               neutralino = webhost_adapter(root, "neutralino"),
               `neutralino-uia` = webhost_adapter(root, "neutralino", cdp = FALSE),
               javafx = javafx_adapter(root), twinbasic = twinbasic_adapter(root), mfc = mfc_adapter(root), access = access_adapter(root),
               `rdp-electron` = rdp_adapter(root, "electron"), `rdp-tk` = rdp_adapter(root, "tk"),
               `vnc-tk` = rdp_adapter(root, "tk", "vncviewer"), `vnc-electron` = rdp_adapter(root, "electron", "vncviewer"),
               `novnc-tk` = rdp_adapter(root, "tk", "novnc"), `novnc-electron` = rdp_adapter(root, "electron", "novnc"),
               `guac-tk` = rdp_adapter(root, "tk", "guac"), `guac-electron` = rdp_adapter(root, "electron", "guac"),
               `tn3270-s3270` = tn3270_adapter(root, "s3270"), `tn3270-wc3270` = tn3270_adapter(root, "wc3270"),
               mshtml = , atl = mshtml_adapter(), hta = mshtml_adapter(hta = TRUE),
               pyside = , `pyside-qtdialog` = qt_adapter(), `pyside-nonames` = qt_adapter(ids = FALSE),
               `pyside-qml` = , `pyside-qml-window` = pyside_qml_adapter(),
               `pyside-qml-plain` = pyside_qml_adapter(named = FALSE),
               `pyside-qml-bare-a11y` = pyside_qml_adapter(cell = "DataItem"),
               `pyside-qml-bare` = pyside_qml_ocr_adapter(root),
               `pyside-web` = electron_adapter(port = 9235L), `pyside-web-uia` = webview2_uia_adapter(host = "qt"))
  rpa_run_log(reset = TRUE)
  started <- Sys.time()
  cat(sprintf("\n== %s: %d round(s) x %d procedures, chaos %.2f%s\n", app, rounds, length(run_list),
              chaos, if (direct) ", direct launch" else ", shortcut launch"))

  results <- list()
  tryCatch({
    t0 <- Sys.time()
    if (!is.null(ad$launch)) {
      ad$launch(ctx, root, direct)   # AUMID, console host, pythonw, ...
    } else if (direct) {
      a <- c(if (app == "hta") file.path(root, "mshtml", "page", "cardiosys.hta"),
             if (app == "dearpygui") file.path(root, "dearpygui", "cardiosys_dpg.py"),
             if (app == "kivy") file.path(root, "kivy", "cardiosys_kivy.py"),
             if (app %in% c("gtk3", "gtk4")) c(file.path(root, "gtk", "cardiosys_gtk.py"), "--gtk", substr(app, 4, 4)),
             if (app %in% c("wx", "wx-grid")) file.path(root, "wx", "cardiosys_wx.py"),
             if (app == "wx-grid") "--grid",
             if (app %in% c("tk86", "tk90")) file.path(root, "tk", "cardiosys_tk.py"),
             if (app == "ctk") file.path(root, "tk", "cardiosys_ctk.py"),
             if (startsWith(app, "pyside")) pyside_args(root, app),
             if (app == "electron") c(file.path(root, "electron"), "--remote-debugging-port=9233"),
             if (app == "canvas") c(file.path(root, "electron"), "--canvas", "--remote-debugging-port=9236"),
             if (app == "webview2") c("--cdp-port", "9234"),
             if (app %in% c("cefforms-cdp", "cefforms-cdp-a11y")) c("--cdp-port", "9237"),
             if (app %in% c("cefwpf-cdp", "cefwpf-cdp-a11y")) c("--cdp-port", "9238"),
             if (startsWith(app, "cef") && endsWith(app, "-a11y")) "--a11y",
             if (app == "qt-qtdialog") "--qt-dialog",
             if (app == "winforms-noscroll") "--no-scroll",
             if (app %in% c("swing", "swing-jab-off")) "--no-jab",
             if (startsWith(app, "win32-50k")) c("--rows", "50000"),
             if (app == "win32-50k-drawn") "--drawn",
             if (startsWith(app, "wpf-20k")) c("--rows", "20000"),
             if (app %in% c("wpf-20k", "wpf-20k-group", "wpf-20k-novirt")) "--row-names",
             if (app == "wpf-20k-group") "--group",
             if (app == "wpf-20k-novirt") "--no-virtualize",
             if (app == "flutter-noids") "--no-ids",
             "--chaos", format(chaos), if (!is.na(seed)) c("--seed", seed), if (fast) "--fast")
      rpa_launch(exe_of(app), args = a)
    } else {
      cis_launch_shortcut(ctx, root)
    }
    ad$login(ctx)
    img <- system2("tasklist", c("/FI", shQuote(paste("PID eq", ctx$pid)), "/FO", "CSV", "/NH"), stdout = TRUE)
    cat(sprintf("  logged in after %.1f s (pid %d, %s)\n", secs(t0), ctx$pid, sub('^"([^"]+)".*', "\\1", img[1])))
    for (r in seq_len(rounds)) {
      for (p in run_list) {
        row <- cis_do_one(ctx, ad, p)
        row$round <- r
        results[[length(results) + 1L]] <- row
        cat(sprintf("  [%d] %-13s %-9s %5.1fs %s\n", r, p, row$status, row$seconds,
                    if (nzchar(row$error)) substr(row$error, 1, 90) else ""))
      }
    }
  }, error = function(e) {
    cls <- setdiff(class(e), c("simpleError", "rlang_error", "error", "condition"))
    cat("  RUN ABORTED:", conditionMessage(e), if (length(cls)) sprintf("[%s]", paste(cls, collapse = ", ")), "\n")
    # A run that stops outside a step (at sign-in, say) leaves its evidence too: the adapter's
    # own, when it has set one up, and always the whole screen with the list of windows.
    if (!is.null(ctx$on_fail)) try(ctx$on_fail(ctx, "run aborted"), silent = TRUE)
    try(cis_abort_evidence(ctx, conditionMessage(e)), silent = TRUE)
  }, finally = {
    if (!is.null(ctx$web)) try(rpa_web_close(ctx$web), silent = TRUE)
    cis_close_explorer(ctx)
    if (!is.null(ad$quit)) try(ad$quit(ctx), silent = TRUE)   # Excel: close the workbook unsaved and quit
    if (!is.na(ctx$pid)) try(tools::pskill(ctx$pid), silent = TRUE)
    if (!is.null(ad$close)) try(ad$close(ctx), silent = TRUE)   # a terminal tab left open
  })

  if (!is.null(ad$report)) try(ad$report(ctx), silent = FALSE)
  res <- if (length(results)) do.call(rbind, results) else data.frame()
  dlg <- if (length(ctx$dialogs)) do.call(rbind, ctx$dialogs) else data.frame()
  steps <- rpa_run_log()
  utils::write.csv(res, file.path(out_dir, "results.csv"), row.names = FALSE)
  utils::write.csv(dlg, file.path(out_dir, "dialogs.csv"), row.names = FALSE)
  utils::write.csv(steps[, setdiff(names(steps), "started")], file.path(out_dir, "steps.csv"), row.names = FALSE)

  ev <- cis_events(ctx$kind, started)
  if (nrow(res)) {
    xc <- cis_cross_check(res, ev)
    mismatch <- xc[xc$runner_ok != xc$app_saved, , drop = FALSE]
    retried <- sum(steps$attempts > 1)
    ok <- res[res$status == "ok", ]
    summary_rows[[app]] <- data.frame(
      app = app, attempted = nrow(res), ok = nrow(ok),
      not_found = sum(res$status == "not_found"), failed = sum(res$status == "failed"),
      mean_s = round(mean(ok$seconds), 1), max_s = round(max(c(0, ok$seconds)), 1),
      dialogs = nrow(dlg), retried_steps = retried,
      log_mismatch = nrow(mismatch), pdfs_valid = sum(ok$pdf_ok),
      access_path = if (is.null(ad$access_path)) "uia" else ad$access_path,
      spass = spass_verdict(res, steps, mismatch, rounds)
    )
    if (nrow(mismatch)) { cat("  event-log mismatches:\n"); print(mismatch) }
    if (length(ctx$ocr_ms) || length(ctx$label_words)) {
      # F-pass figures for adapters that read the screen ("Uncovered Windows app types" report: p95 action under 2 s,
      # OCR word accuracy on the CardioSys labels).
      q <- function(x) if (length(x)) round(stats::quantile(x, 0.95, names = FALSE), 2) else NA
      cat(sprintf("  fallback: p95 step %.2f s (n=%d); OCR reads %d, p95 %.0f ms; label words %d/%d (%.2f%%)\n",
                  q(steps$elapsed_sec[steps$status == "ok"]), sum(steps$status == "ok"), length(ctx$ocr_ms), q(ctx$ocr_ms),
                  sum(ctx$label_hits), sum(ctx$label_words),
                  100 * sum(ctx$label_hits) / max(1, sum(ctx$label_words))))
      if (length(ctx$label_miss)) { cat("  labels missed:\n"); print(table(ctx$label_miss)) }
      if (length(ctx$empty_copies)) cat(sprintf("  read-back copies that came back empty: %d\n", length(ctx$empty_copies)))
      if (length(ctx$second_reads)) cat(sprintf("  values read only at the second OCR setting: %d\n", length(ctx$second_reads)))
    }
    if (nrow(dlg)) { cat("  dialogs answered:\n"); print(as.data.frame(table(kind = dlg$kind, answer = dlg$answer, text = substr(dlg$text, 1, 40))) |> subset(Freq > 0), row.names = FALSE) }
  }
}

if (length(summary_rows)) {
  cat("\n== summary\n")
  s <- do.call(rbind, summary_rows)
  print(s, row.names = FALSE)
  utils::write.csv(s, file.path(root, "out", "summary.csv"), row.names = FALSE)
}
