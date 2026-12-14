# CardioSys WinUI 3 (Windows App SDK), packaged (launched by AUMID) and unpackaged (self-contained
# exe). What WinUI puts in the robot's way:
#   - The packaged build has no exe to start: it is launched through
#     shell:AppsFolder\<PackageFamilyName>!App (explorer hands it to the app model, so there is no
#     child process to keep), the PID comes from the sign-in window, and the app reads its switches
#     from %TEMP%\cardiosys\winui-options.txt instead of a command line.
#   - Popups (ComboBox dropdowns, MenuBar flyouts) are separate windows of class
#     Microsoft.UI.Content.PopupWindowSiteBridge ("Pop-upHost"). EnumWindows lists them as
#     top-level windows, but in UIA they sit under the main window, not under the desktop.
#   - "No procedure found", "Record not filled" and "Unsigned report" are ContentDialogs: drawn in
#     the main window (a Window of class Popup named after the dialog title), with no window of
#     their own and no #32770, so they are answered through ctx$answer_inpage.
#   - Export PDF... opens GetSaveFileNameW on the UI thread, so a UIA Invoke on it does not return
#     until the dialog closes; it is clicked with the mouse.
#   - Home is a NavigationViewItem (a ListItem with no AutomationId), and the result row is a
#     ListViewItem with no name: the row is clicked through its procedure-number Text.
# Once a round the adapter also stresses two WinUI-only behaviours:
#   - tab tear-out: the Haemodynamics tab is dragged out of the TabView into a new top-level
#     window ("CardioSys — WinUI tab"), then that window is closed, which puts the tab back;
#   - minimise/restore with the Report type dropdown open: the dropdown's popup window must come
#     back with the main window and take the click that picks the report type. After that WinUI
#     shows its popup windows again, empty (ghosts), every time the window is restored, and they
#     stay until the app exits. A popup counts as open only when it holds the item being looked
#     for, and a click on an element a ghost covers goes through UIA instead (see press()).
# Both builds log to winui-events.jsonl; the "start" event says which build ran.

winui_adapter <- function(root, packaged = TRUE) {
  host_class <- "Microsoft.UI.Content.PopupWindowSiteBridge"
  report_type <- "Catheterisation report"
  prompts <- "^(No procedure found|Record not filled|Unsigned report)"
  torn_title <- paste("CardioSys", EM, "WinUI tab")
  exe <- file.path(root, "winui", "build", "unpackaged", "CardioSysWinUI.exe")
  bump <- function(ctx, key, n = 1L) ctx$wk[[key]] <- (ctx$wk[[key]] %||% 0L) + n

  # Visible popup windows of the app (rpa_windows() lists only visible top-level windows).
  popup_hosts <- function(ctx) {
    w <- tryCatch(rpa_windows(), error = function(e) NULL)
    if (is.null(w)) return(data.frame())
    w[w$pid == ctx$pid & w$class_name == host_class, , drop = FALSE]
  }
  # The item `name` in whichever of the app's popup windows holds it, or NULL. A ghost popup has
  # no items, so it is never returned.
  host_item <- function(ctx, name, type) {
    if (!nrow(popup_hosts(ctx))) return(NULL)
    # In UIA the popup windows are children of the main window, not of the desktop.
    hs <- tryCatch(rpa_find_all(ctx$main, class_name = host_class, max_depth = 2), error = function(e) list())
    for (h in hs) {
      it <- try_find(h, name = name, control_type = type, exact = TRUE)
      if (on_screen(it)) return(it)
    }
    NULL
  }
  dropdown_open <- function(ctx) !is.null(host_item(ctx, report_type, "ListItem"))
  wait_item <- function(ctx, name, type, label) {
    it <- NULL
    rpa_wait_for(function() { it <<- host_item(ctx, name, type); !is.null(it) }, timeout = 5, label = label)
    it
  }
  # Click `el` with the mouse, unless one of the app's popup windows covers its centre. After a
  # minimise/restore WinUI shows its popup windows again, empty, and they stay until the app
  # exits (neither Esc nor a click elsewhere hides them). One sat over the combo box and the
  # buttons of a ContentDialog, and a mouse click on Yes did nothing. A covered element is pressed
  # through UIA instead, and counted. Items inside an open popup are clicked with rpa_click().
  press <- function(ctx, el) {
    i <- info(el)
    x <- (i$left + i$right) / 2
    y <- (i$top + i$bottom) / 2
    h <- popup_hosts(ctx)
    if (nrow(h) && any(x >= h$left & x < h$right & y >= h$top & y < h$bottom)) {
      bump(ctx, "ghost_rerouted")
      if ("Invoke" %in% i$patterns) return(invisible(rpa_click(el, method = "invoke")))
      if ("ExpandCollapse" %in% i$patterns) return(invisible(rpa_expand(el)))
      if ("SelectionItem" %in% i$patterns) return(invisible(rpa_select(el, method = "pattern")))
    }
    invisible(rpa_click(el, method = "mouse"))
  }
  torn_window <- function(ctx) {
    w <- tryCatch(rpa_windows(), error = function(e) NULL)
    if (is.null(w) || !any(w$pid == ctx$pid & w$name == torn_title)) return(NULL)
    tryCatch(rpa_window(paste0("^", torn_title, "$"), pid = ctx$pid, regex = TRUE), error = function(e) NULL)
  }

  # The open ContentDialog: its Popup window sits three levels under the main window. Its title
  # can match too ("Unsigned report"), so the longest matching text is the message.
  content_dialog <- function(m) {
    ds <- tryCatch(rpa_find_all(m, control_type = "Window", class_name = "Popup", max_depth = 3),
                   error = function(e) list())
    for (d in ds) {
      ts <- Filter(on_screen, tryCatch(rpa_find_all(d, name = prompts, control_type = "Text", regex = TRUE),
                                       error = function(e) list()))
      if (length(ts)) {
        txt <- vapply(ts, function(t) info(t)$name, "")
        return(list(el = d, text = txt[[which.max(nchar(txt))]]))
      }
    }
    NULL
  }

  answer_inpage <- function(ctx) {
    m <- ctx$main
    if (is.null(m)) return(FALSE)
    d <- content_dialog(m)
    if (is.null(d)) return(FALSE)
    buttons <- vapply(rpa_find_all(d$el, control_type = "Button"), function(b) info(b)$name, "")
    ans <- cis_choose(ctx, d$text, buttons)
    press(ctx, rpa_find(d$el, name = ans, control_type = "Button", exact = TRUE))
    cis_note_dialog(ctx, "contentdialog", d$text, ans)
    tryCatch(rpa_wait_for(function() is.null(content_dialog(m)), timeout = 5, label = "dialog to close"),
             error = function(e) NULL)
    TRUE
  }

  tab_item <- function(m, t) try_find(m, name = t, control_type = "TabItem", exact = TRUE)
  combo <- function(m) rpa_wait_find(m, name = "Report type", control_type = "ComboBox", timeout = 5)
  save_as_open <- function(ctx) {
    !is.null(tryCatch(rpa_window("Save report as", class_name = "#32770", pid = ctx$pid),
                      error = function(e) NULL))
  }

  # Drag Haemodynamics out of the tab strip into a window of its own, then close that window.
  tear_out <- function(ctx) {
    m <- ctx$main
    # Pressing an unselected tab selects it, and entering a tab can raise the session warning
    # (chaos). That modal box would swallow the rest of the drag, so the tab is selected first,
    # in its own step, and the drag starts on the tab that is already selected.
    cis_step(ctx, "select tab to tear out", function() {
      press(ctx, rpa_wait_find(m, name = "Haemodynamics", control_type = "TabItem", exact = TRUE, timeout = 5))
    }, function() on_screen(try_find(m, name = "LVEF (%)", control_type = "Text", exact = TRUE)), timeout = 5)
    cis_step(ctx, "tear out tab", function() {
      t <- rpa_wait_find(m, name = "Haemodynamics", control_type = "TabItem", exact = TRUE, timeout = 5)
      # Right after Open the tab strip is still animating in (a tab 4 px tall in a probe).
      rpa_wait_for(function() { i <- info(t); i$bottom - i$top > 20 }, timeout = 3, label = "tab strip to settle")
      # A chaos warning that opened meanwhile would swallow the drag: answer it first.
      if (cis_answer_all(ctx) > 0L) Sys.sleep(0.3)
      i <- info(t)
      x <- (i$left + i$right) / 2
      y <- (i$top + i$bottom) / 2
      rpa_mouse_drag(x, y, x + 60, y + 300, steps = 40L, step_ms = 25L)
    }, function() !is.null(torn_window(ctx)) && is.null(tab_item(m, "Haemodynamics")), timeout = 6)
    bump(ctx, "torn")
    cis_step(ctx, "tab back", function() {
      tw <- torn_window(ctx)
      if (!is.null(tw)) rpa_window_close(tw)
    }, function() is.null(torn_window(ctx)) && on_screen(tab_item(m, "Haemodynamics")), timeout = 6)
    bump(ctx, "returned")
  }

  # Open the dropdown, minimise the window, restore it. The dropdown's popup window should hide
  # with the main window and come back with it; the report-type step then clicks inside it.
  minimise_probe <- function(ctx) {
    m <- ctx$main
    cis_step(ctx, "minimise probe", function() {
      if (!dropdown_open(ctx)) press(ctx, combo(m))
      wait_item(ctx, report_type, "ListItem", "Report type dropdown")
      rpa_window_minimize(m)
      Sys.sleep(0.8)
      if (nrow(popup_hosts(ctx))) bump(ctx, "popup_left_while_minimised")
      rpa_window_restore(m)
      Sys.sleep(0.8)
    }, function() dropdown_open(ctx), timeout = 5)
    bump(ctx, "minimised")
  }

  list(
    answer_inpage_fn = answer_inpage,

    launch = function(ctx, root, direct) {
      o <- ctx$opts
      a <- c("--chaos", format(o$chaos), if (!is.na(o$seed)) c("--seed", o$seed), if (isTRUE(o$fast)) "--fast")
      ctx$wk <- list()
      if (packaged) {
        dir <- file.path(Sys.getenv("TEMP"), "cardiosys")
        dir.create(dir, recursive = TRUE, showWarnings = FALSE)
        writeLines(paste(a, collapse = " "), file.path(dir, "winui-options.txt"))
        pfn <- system2("powershell", c("-NoProfile", "-Command",
                                       shQuote("(Get-AppxPackage CardioSysWinUI).PackageFamilyName")), stdout = TRUE)
        pfn <- trimws(pfn[nzchar(trimws(pfn))])
        if (length(pfn) != 1L) {
          stop("CardioSysWinUI is not registered for this user. In stress/winui/CardioSysWinUI run: ",
               "dotnet run -p:WinAppRunNoLaunch=true", call. = FALSE)
        }
        ctx$launched <- Sys.time()
        system2("explorer.exe", paste0("shell:AppsFolder\\", pfn, "!App"), wait = FALSE)
      } else {
        ctx$launched <- Sys.time()
        rpa_launch(normalizePath(exe, mustWork = TRUE), args = a)
      }
    },

    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      rpa_wait_window(cis_signin, timeout = 30)
      ctx$wk$cold_s <- secs(ctx$launched)
      cis_login_native(ctx)
    },

    search = function(ctx, proc_no) {
      m <- ctx$main
      cis_step(ctx, "search", function() {
        rpa_type(rpa_wait_find(m, control_type = "Edit", timeout = 5), proc_no)
        press(ctx, rpa_find(m, name = "Search", control_type = "Button", exact = TRUE))
      }, function() {
        ctx$not_found || on_screen(try_find(m, name = proc_no, control_type = "Text", exact = TRUE))
      })
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "open", function() {
        press(ctx, rpa_find(m, name = ctx$proc, control_type = "Text", exact = TRUE))
        btn <- rpa_wait_until_enabled(rpa_find(m, name = "Open", control_type = "Button", exact = TRUE), timeout = 5)
        press(ctx, btn)
      }, function() on_screen(tab_item(m, "Summary")))
      if (identical(ctx$proc, ctx$run_first)) tear_out(ctx)
    },

    tab = function(ctx, t) {
      m <- ctx$main
      cis_step(ctx, paste("tab", t), function() {
        press(ctx, rpa_wait_find(m, name = t, control_type = "TabItem", exact = TRUE, timeout = 5))
      }, function() {
        if (t != "Reports") return(TRUE)
        on_screen(try_find(m, name = "Report type", control_type = "ComboBox"))
      }, timeout = 5)
    },

    export = function(ctx) {
      m <- ctx$main
      # The first found row of the round is CP-2026-0001 (run_first).
      if (identical(ctx$proc, ctx$run_first)) minimise_probe(ctx)
      after_min <- identical(ctx$proc, ctx$run_first)
      cis_step(ctx, "report type", function() {
        if (!dropdown_open(ctx)) press(ctx, combo(m))
        wait_item(ctx, report_type, "ListItem", "Report type dropdown")
        Sys.sleep(0.3)   # the dropdown slides open
        rpa_click(wait_item(ctx, report_type, "ListItem", "Report type item"), method = "mouse")
      }, function() {
        !dropdown_open(ctx) &&
          on_screen(try_find(m, name = paste("Report type:", report_type), control_type = "Text", exact = TRUE))
      }, timeout = 5)
      # A popup window still shown a second after the pick, with nothing in it, is a ghost.
      if (nrow(popup_hosts(ctx))) {
        Sys.sleep(1)
        if (nrow(popup_hosts(ctx)) && !dropdown_open(ctx)) bump(ctx, if (after_min) "ghost_after_min" else "ghost")
      }
      cis_step(ctx, "export", function() {
        press(ctx, rpa_find(m, name = "Actions", control_type = "MenuItem", exact = TRUE))
        item <- wait_item(ctx, "Export PDF...", "MenuItem", "Actions menu")
        Sys.sleep(0.3)   # the flyout fades in
        rpa_click(item, method = "mouse")
      }, function() save_as_open(ctx), timeout = 8)
    },

    home = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "home", function() {
        press(ctx, rpa_find(m, name = "Home", control_type = "ListItem", exact = TRUE))
      }, function() {
        on_screen(try_find(m, name = "Search", control_type = "Button", exact = TRUE)) &&
          !on_screen(tab_item(m, "Summary"))
      })
    },

    report = function(ctx) {
      wk <- ctx$wk
      f <- file.path(Sys.getenv("TEMP"), "cardiosys", "winui-events.jsonl")
      ln <- if (file.exists(f)) readLines(f, warn = FALSE, encoding = "UTF-8") else character()
      st <- grep('"event":"start"', ln)
      ln <- if (length(st)) ln[max(st):length(ln)] else ln
      ms <- sub('.*"ms":"([0-9]+)".*', "\\1", grep('"event":"signin_shown"', ln, value = TRUE))
      cat(sprintf("  winui %s: launch to sign-in window %.2f s (app: %s ms after process start)\n",
                  if (packaged) "packaged (AUMID)" else "unpackaged (exe)", wk$cold_s %||% NA,
                  if (length(ms)) ms[1] else "?"))
      cat(sprintf("  tear-out: %d torn out, %d put back (app log: %d tab_torn_out, %d tab_returned)\n",
                  wk$torn %||% 0L, wk$returned %||% 0L,
                  sum(grepl('"event":"tab_torn_out"', ln)), sum(grepl('"event":"tab_returned"', ln))))
      cat(sprintf("  minimise/restore with dropdown open: %d, popup still shown while minimised: %d\n",
                  wk$minimised %||% 0L, wk$popup_left_while_minimised %||% 0L))
      cat(sprintf("  empty popup window left shown after picking the report type: %d after minimise/restore, %d otherwise\n",
                  wk$ghost_after_min %||% 0L, wk$ghost %||% 0L))
      cat(sprintf("  clicks on an element under an empty popup window, pressed through UIA instead: %d\n",
                  wk$ghost_rerouted %||% 0L))
    }
  )
}
