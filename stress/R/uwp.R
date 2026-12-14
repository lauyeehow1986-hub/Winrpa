# CardioSys UWP (Windows.UI.Xaml on modern .NET, AppContainer). What UWP puts in the robot's way:
#   - The window found by title is not the app's. The top-level window is an ApplicationFrameWindow
#     owned by ApplicationFrameHost.exe; the app's own Windows.UI.Core.CoreWindow is a child of it.
#     The adapter finds the frame by title, descends to the CoreWindow, and takes the PID from
#     there, checking that it is CardioSysUwp.exe (the runner kills ctx$pid when it finishes, and
#     ApplicationFrameHost hosts every UWP window on the desktop).
#   - The app is launched by AUMID through the shell: no child process, no command line. The
#     switches go to options.txt in the package's LocalState folder, and the app's event log is
#     there too, so the runner is told where to read it (option cis.events_file.uwp).
#   - Save As is a FileSavePicker. Its dialog belongs to the picker host process, not to the app,
#     and so does the "already exists" prompt, so the adapter supplies its own save_as.
#   - The session warning is a MessageDialog: a top-level Shell_Dialog window of the app's own
#     process, outside the frame, and it disables the CoreWindow until it is answered. The other
#     prompts are ContentDialogs, drawn in the CoreWindow's popup layer. Both are answered through
#     ctx$answer_inpage.
#   - Menu flyouts (Actions > Export PDF...) open in the frame's PopupHost window, not in the
#     CoreWindow, so the menu item is found from the frame.
#   - Minimised, the app is suspended. Once a round the adapter minimises the window, waits until
#     the app logs "suspend", restores it, waits for "resume", and carries on.

uwp_adapter <- function(root) {
  report_type <- "Catheterisation report"
  prompts <- "^(No procedure found|Record not filled|Unsigned report|Session will expire|Wrong user ID)"
  frame_class <- "ApplicationFrameWindow"
  core_class <- "Windows.UI.Core.CoreWindow"
  bump <- function(ctx, key, n = 1L) ctx$wk[[key]] <- (ctx$wk[[key]] %||% 0L) + n
  pfn <- function() {
    out <- system2("powershell", c("-NoProfile", "-Command",
                                   shQuote("(Get-AppxPackage CardioSysUwp).PackageFamilyName")), stdout = TRUE)
    out <- trimws(out[nzchar(trimws(out))])
    if (length(out) != 1L) {
      stop("CardioSysUwp is not registered for this user. See stress/uwp/README.md (Add-AppxPackage -Register).",
           call. = FALSE)
    }
    out
  }
  local_state <- function(ctx) file.path(Sys.getenv("LOCALAPPDATA"), "Packages", ctx$pfn, "LocalState")
  events_file <- function(ctx) file.path(local_state(ctx), "uwp-events.jsonl")
  log_events <- function(ctx) {
    f <- events_file(ctx)
    if (file.exists(f)) readLines(f, warn = FALSE, encoding = "UTF-8") else character()
  }
  # Events logged after line `from` of the app's log.
  logged_since <- function(ctx, from, event) {
    ln <- log_events(ctx)
    sum(grepl(sprintf('"event":"%s"', event), ln[seq_along(ln) > from], fixed = TRUE))
  }
  image_of <- function(pid) {
    img <- system2("tasklist", c("/FI", shQuote(paste("PID eq", pid)), "/FO", "CSV", "/NH"), stdout = TRUE)
    sub('^"([^"]+)".*', "\\1", img[1])
  }

  # The frame whose title starts with `title`, and the app's CoreWindow inside it.
  frame_of <- function(title) {
    tryCatch(rpa_window(paste0("^", title), class_name = frame_class, regex = TRUE), error = function(e) NULL)
  }
  core_of <- function(frame) {
    if (is.null(frame)) return(NULL)
    tryCatch(rpa_find(frame, class_name = core_class, max_depth = 2), error = function(e) NULL)
  }

  # The open ContentDialog: the prompt's text and its buttons, in the CoreWindow's popup layer.
  # The page itself has no Yes, No or OK button, so any on screen belong to the dialog.
  in_window_dialog <- function(m) {
    ts <- Filter(on_screen, tryCatch(rpa_find_all(m, name = prompts, control_type = "Text", regex = TRUE),
                                     error = function(e) list()))
    if (!length(ts)) return(NULL)
    txt <- vapply(ts, function(t) info(t)$name, "")
    bs <- Filter(on_screen, tryCatch(rpa_find_all(m, name = "^(Yes|No|OK)$", control_type = "Button", regex = TRUE),
                                     error = function(e) list()))
    if (!length(bs)) return(NULL)
    list(text = txt[[which.max(nchar(txt))]], buttons = bs)
  }

  # The open MessageDialog: a Shell_Dialog top-level window owned by the app's process.
  message_dialog <- function(ctx) {
    w <- tryCatch(rpa_windows(), error = function(e) NULL)
    if (is.null(w)) return(NULL)
    w <- w[w$class_name == "Shell_Dialog" & w$pid == ctx$pid, , drop = FALSE]
    if (!nrow(w)) return(NULL)
    el <- tryCatch(rpa_window(w$name[1], class_name = "Shell_Dialog", pid = w$pid[1]), error = function(e) NULL)
    if (is.null(el)) return(NULL)
    d <- in_window_dialog(el)
    if (!is.null(d)) d$hwnd <- w$hwnd[1]
    d
  }

  answer_inpage <- function(ctx) {
    m <- ctx$main
    if (is.null(m)) return(FALSE)
    d <- message_dialog(ctx)
    kind <- "messagedialog"
    if (is.null(d)) {
      d <- in_window_dialog(m)
      kind <- "contentdialog"
    }
    if (is.null(d)) return(FALSE)
    names <- vapply(d$buttons, function(b) info(b)$name, "")
    ans <- cis_choose(ctx, d$text, names)
    rpa_click(d$buttons[[match(ans, names)]], method = "mouse")
    cis_note_dialog(ctx, kind, d$text, ans)
    gone <- if (kind == "messagedialog") function() is.null(message_dialog(ctx)) else function() is.null(in_window_dialog(m))
    tryCatch(rpa_wait_for(gone, timeout = 5, label = "dialog to close"), error = function(e) NULL)
    if (kind == "messagedialog") bump(ctx, "messagedialogs")
    TRUE
  }

  # ---- the FileSavePicker, in the picker host's process ------------------------------------
  picker_titles <- c("Save As", "Save as")
  # Visible file dialogs (#32770) not owned by the app: the picker and its replace prompt.
  picker_windows <- function(ctx) {
    w <- tryCatch(rpa_windows(), error = function(e) NULL)
    if (is.null(w)) return(data.frame())
    w <- w[w$class_name == "#32770" & w$pid != ctx$pid, , drop = FALSE]
    if (!nrow(w)) return(w)
    w$image <- vapply(w$pid, function(p) ctx$images[[as.character(p)]] %||% {
      ctx$images[[as.character(p)]] <- image_of(p)
      ctx$images[[as.character(p)]]
    }, "")
    w[w$image == "PickerHost.exe", , drop = FALSE]
  }
  picker <- function(ctx) {
    w <- picker_windows(ctx)
    w <- w[w$name %in% picker_titles, , drop = FALSE]
    if (!nrow(w)) return(NULL)
    tryCatch(rpa_window(w$name[1], class_name = "#32770", pid = w$pid[1]), error = function(e) NULL)
  }
  # "<file> already exists. Do you want to replace it?" (Confirm Save As), also the picker's.
  answer_replace <- function(ctx) {
    w <- picker_windows(ctx)
    w <- w[!w$name %in% picker_titles, , drop = FALSE]
    if (!nrow(w)) return(FALSE)
    el <- tryCatch(rpa_window(w$name[1], class_name = "#32770", pid = w$pid[1]), error = function(e) NULL)
    if (is.null(el)) return(FALSE)
    tr <- rpa_inspect_tree(el, max_depth = 4)
    texts <- tr$name[tr$control_type == "Text" & nzchar(tr$name)]
    text <- if (length(texts)) texts[[which.max(nchar(texts))]] else w$name[1]
    if (!cis_known_prompt(paste(c(w$name[1], texts), collapse = " "))) {
      stop(sprintf("A dialog is still open in the picker ('%s': %s); it is not one of CardioSys's prompts, so it was left for a person to answer.",
                   w$name[1], substr(text, 1, 120)), call. = FALSE)
    }
    buttons <- unique(tr$name[tr$control_type == "Button" & nzchar(tr$name) & tr$name != "Close"])
    ans <- cis_choose(ctx, text, buttons)
    rpa_click(rpa_find(el, name = ans, control_type = "Button", exact = TRUE), method = "mouse")
    cis_note_dialog(ctx, "picker", text, ans)
    hwnd <- w$hwnd[1]
    tryCatch(rpa_wait_for(function() !hwnd %in% picker_windows(ctx)$hwnd, timeout = 5, label = "replace prompt to close"),
             error = function(e) NULL)
    TRUE
  }

  save_as <- function(ctx, path) {
    sv <- NULL
    cis_until(ctx, function() { sv <<- picker(ctx); !is.null(sv) }, timeout = 15, label = "FileSavePicker")
    started <- Sys.time()
    bump(ctx, "picker")
    if (is.null(ctx$wk$picker_pid)) ctx$wk$picker_pid <- info(sv)$pid
    parts <- file_dialog_parts(sv, "#32770")
    rpa_type(parts$name, normalizePath(path, winslash = "\\", mustWork = FALSE))
    rpa_click(parts$ok(), method = "mouse")
    cis_until(ctx, function() {
      answer_replace(ctx)
      file.exists(path) && file.mtime(path) >= started - 1 && is.null(picker(ctx)) &&
        on_screen(try_find(ctx$main, name = paste0("^Saved .*", basename(path), "$"), control_type = "Text", regex = TRUE))
    }, timeout = 15, label = "PDF on disk")
  }

  cancel_picker <- function(ctx) {
    for (k in 1:3) {
      sv <- picker(ctx)
      if (is.null(sv)) return(invisible(TRUE))
      try(rpa_click(file_dialog_parts(sv, "#32770")$cancel(), method = "mouse"), silent = TRUE)
      Sys.sleep(0.4)
    }
    invisible(is.null(picker(ctx)))
  }

  # ---- minimise, suspend, resume -----------------------------------------------------------
  suspend_probe <- function(ctx) {
    cis_step(ctx, "minimise and suspend", function() {
      from <- length(log_events(ctx))
      t0 <- Sys.time()
      rpa_window_minimize(ctx$frame)
      # Windows suspends a minimised UWP app after a few seconds.
      rpa_wait_for(function() logged_since(ctx, from, "suspend") > 0L, timeout = 30, label = "app to log suspend")
      ctx$wk$suspend_s <- c(ctx$wk$suspend_s, secs(t0))
      # Try one UIA find into the suspended app and record whether it answered. The app's UI
      # thread is frozen, so its UIA provider cannot serve the page's elements until it resumes.
      t1 <- Sys.time()
      ok <- !is.null(tryCatch(rpa_find(ctx$main, name = "Report type", control_type = "ComboBox"), error = function(e) NULL))
      ctx$wk$uia_suspended <- c(ctx$wk$uia_suspended, if (ok) secs(t1) else NA_real_)
      from <- length(log_events(ctx))
      t2 <- Sys.time()
      rpa_window_restore(ctx$frame)
      rpa_wait_for(function() logged_since(ctx, from, "resume") > 0L, timeout = 15, label = "app to log resume")
      ctx$wk$resume_s <- c(ctx$wk$resume_s, secs(t2))
    }, function() on_screen(try_find(ctx$main, name = "Report type", control_type = "ComboBox")), timeout = 10)
    bump(ctx, "suspended")
  }

  combo <- function(m) rpa_wait_find(m, name = "Report type", control_type = "ComboBox", timeout = 5)
  tab_item <- function(m, t) try_find(m, name = t, control_type = "TabItem", exact = TRUE)

  list(
    answer_inpage_fn = answer_inpage,
    save_as = save_as,

    launch = function(ctx, root, direct) {
      o <- ctx$opts
      a <- c("--chaos", format(o$chaos), if (!is.na(o$seed)) c("--seed", o$seed), if (isTRUE(o$fast)) "--fast")
      ctx$wk <- list()
      ctx$images <- list()
      ctx$pfn <- pfn()
      dir.create(local_state(ctx), recursive = TRUE, showWarnings = FALSE)
      writeLines(paste(a, collapse = " "), file.path(local_state(ctx), "options.txt"))
      options(cis.events_file.uwp = events_file(ctx))
      ctx$launched <- Sys.time()
      system2("explorer.exe", paste0("shell:AppsFolder\\", ctx$pfn, "!App"), wait = FALSE)
    },

    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      fr <- NULL
      rpa_wait_for(function() { fr <<- frame_of(cis_signin); !is.null(fr) }, timeout = 30, label = "sign-in frame")
      core <- NULL
      rpa_wait_for(function() { core <<- core_of(fr); !is.null(core) }, timeout = 10, label = "CoreWindow in the frame")
      ctx$wk$cold_s <- secs(ctx$launched)
      ctx$wk$frame_pid <- info(fr)$pid
      ctx$wk$frame_image <- image_of(ctx$wk$frame_pid)
      pid <- info(core)$pid
      if (!identical(image_of(pid), "CardioSysUwp.exe")) {
        stop(sprintf("The CoreWindow in the CardioSys frame belongs to pid %s (%s), not CardioSysUwp.exe.", pid, image_of(pid)),
             call. = FALSE)
      }
      ctx$pid <- pid
      ctx$frame <- fr
      ctx$main <- core
      eds <- NULL
      rpa_wait_for(function() { eds <<- by_top(rpa_find_all(core, control_type = "Edit")); length(eds) >= 2L },
                   timeout = 10, label = "sign-in fields")
      rpa_type(eds[[1]], "cardio1")
      rpa_type(eds[[2]], cis_password(), secret = TRUE)
      rpa_click(rpa_find(core, name = "Log in", control_type = "Button", exact = TRUE), method = "mouse")
      cis_until(ctx, function() !is.null(frame_of(cis_titles[["uwp"]])) &&
                  on_screen(try_find(core, name = "Search", control_type = "Button", exact = TRUE)),
                timeout = 30, label = "main page")
      ctx$frame <- frame_of(cis_titles[["uwp"]])
    },

    search = function(ctx, proc_no) {
      m <- ctx$main
      cis_step(ctx, "search", function() {
        rpa_type(rpa_wait_find(m, control_type = "Edit", timeout = 5), proc_no)
        rpa_click(rpa_find(m, name = "Search", control_type = "Button", exact = TRUE), method = "mouse")
      }, function() {
        ctx$not_found || on_screen(try_find(m, name = proc_no, control_type = "Text", exact = TRUE))
      })
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "open", function() {
        rpa_click(rpa_find(m, name = ctx$proc, control_type = "Text", exact = TRUE), method = "mouse")
        btn <- rpa_wait_until_enabled(rpa_find(m, name = "Open", control_type = "Button", exact = TRUE), timeout = 5)
        rpa_click(btn, method = "mouse")
      }, function() on_screen(tab_item(m, "Summary")))
    },

    tab = function(ctx, t) {
      m <- ctx$main
      cis_step(ctx, paste("tab", t), function() {
        rpa_click(rpa_wait_find(m, name = t, control_type = "TabItem", exact = TRUE, timeout = 5), method = "mouse")
      }, function() {
        if (t != "Reports") return(TRUE)
        on_screen(try_find(m, name = "Report type", control_type = "ComboBox"))
      }, timeout = 5)
    },

    export = function(ctx) {
      m <- ctx$main
      # The first found row of the round is CP-2026-0001 (run_first).
      if (identical(ctx$proc, ctx$run_first)) suspend_probe(ctx)
      cis_step(ctx, "report type", function() {
        rpa_click(combo(m), method = "mouse")
        it <- rpa_wait_find(m, name = report_type, control_type = "ListItem", exact = TRUE, timeout = 5)
        Sys.sleep(0.3)   # the dropdown slides open
        rpa_click(it, method = "mouse")
      }, function() {
        on_screen(try_find(m, name = paste("Report type:", report_type), control_type = "Text", exact = TRUE))
      }, timeout = 5)
      cis_step(ctx, "export", function() {
        rpa_click(rpa_find(m, name = "Actions", control_type = "MenuItem", exact = TRUE), method = "mouse")
        it <- rpa_wait_find(ctx$frame, name = "Export PDF...", control_type = "MenuItem", exact = TRUE, timeout = 5)
        Sys.sleep(0.3)   # the flyout fades in
        rpa_click(it, method = "mouse")
      }, function() !is.null(picker(ctx)), timeout = 8)
    },

    home = function(ctx) {
      m <- ctx$main
      cancel_picker(ctx)
      cis_step(ctx, "home", function() {
        rpa_click(rpa_find(m, name = "Home", control_type = "ListItem", exact = TRUE), method = "mouse")
      }, function() {
        on_screen(try_find(m, name = "Search", control_type = "Button", exact = TRUE)) &&
          !on_screen(tab_item(m, "Summary"))
      })
    },

    report = function(ctx) {
      wk <- ctx$wk
      ln <- if (!is.null(ctx$pfn)) log_events(ctx) else character()
      st <- grep('"event":"start"', ln)
      ln <- if (length(st)) ln[max(st):length(ln)] else ln
      ms <- sub('.*"ms":"([0-9]+)".*', "\\1", grep('"event":"signin_shown"', ln, value = TRUE))
      cat(sprintf("  uwp: launch to sign-in frame %.2f s (app: %s ms after process start)\n",
                  wk$cold_s %||% NA, if (length(ms)) ms[1] else "?"))
      cat(sprintf("  frame window pid %s (%s); app pid %s (CoreWindow); picker pid %s\n",
                  wk$frame_pid %||% "?", wk$frame_image %||% "?", ctx$pid, wk$picker_pid %||% "?"))
      f <- function(x) if (length(x)) sprintf("%.1f-%.1f s", min(x, na.rm = TRUE), max(x, na.rm = TRUE)) else "-"
      cat(sprintf("  minimise/suspend/resume: %d (app log: %d suspend, %d resume); minimise to suspend %s, restore to resume %s\n",
                  wk$suspended %||% 0L, sum(grepl('"event":"suspend"', ln)), sum(grepl('"event":"resume"', ln)),
                  f(wk$suspend_s), f(wk$resume_s)))
      cat(sprintf("  UIA find while suspended: %d ok, %d failed\n",
                  sum(!is.na(wk$uia_suspended)), sum(is.na(wk$uia_suspended))))
      cat(sprintf("  FileSavePicker dialogs filled: %d; MessageDialogs (Shell_Dialog) answered: %d\n",
                  wk$picker %||% 0L, wk$messagedialogs %||% 0L))
    }
  )
}
