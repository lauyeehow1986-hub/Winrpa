# CardioSys .NET MAUI (net10.0-windows10.0.19041.0, unpackaged), two apps:
#   - maui: native MAUI pages. WinUI 3 underneath, but every control is made by a MAUI handler.
#   - maui-blazor: a Razor component in a BlazorWebView (WebView2 inside the WinUI host).
# What MAUI puts in the robot's way:
#   - Sign-in and the main screen are one window (WinUIDesktopWin32WindowClass) renamed in place.
#   - DisplayAlertAsync is a WinUI ContentDialog inside the window: a Window of class "Popup" in
#     the window's tree, no #32770. In the Blazor app the session warning and the login failure
#     are such dialogs drawn over the web view, while "No procedure found", "Record not filled"
#     and "Unsigned report" are the page's own modal: two dialog systems in one window.
#   - The record is a TabbedPage on a NavigationPage: NavigationView items for tabs, and a back
#     button that pops the page without the app's Home logic, so it must not be taken for Home.
#   - Home is an icon-only toolbar button; Export PDF... is in the command bar's "More" overflow.
#   - Export PDF... opens GetSaveFileNameW on the UI thread, so it is clicked with the mouse.
#   - --rows 20000: one virtualising CollectionView; the row is brought into view with the
#     list's ScrollPattern and the mouse wheel (sk_scroll_to, in avalonia.R), then clicked.
#   - --no-ids drops every AutomationId.
# The native app logs to maui-events.jsonl, the Blazor app to maui-blazor-events.jsonl.

maui_prompts <- "^(No procedure found|Record not filled|Unsigned report|Session will expire|Wrong user ID)"

# The open ContentDialog in window m: a Window of class Popup holding the message. The title can
# match too ("Unsigned report"), so the longest matching text is the message.
maui_content_dialog <- function(m) {
  ds <- tryCatch(rpa_find_all(m, control_type = "Window", class_name = "Popup", max_depth = 6),
                 error = function(e) list())
  for (d in ds) {
    ts <- Filter(on_screen, tryCatch(rpa_find_all(d, name = maui_prompts, control_type = "Text", regex = TRUE),
                                     error = function(e) list()))
    if (length(ts)) {
      txt <- vapply(ts, function(t) info(t)$name, "")
      return(list(el = d, text = txt[[which.max(nchar(txt))]]))
    }
  }
  NULL
}

maui_answer_dialog <- function(ctx) {
  m <- ctx$main
  if (is.null(m) || nrow(save_as_windows(ctx$pid))) return(FALSE)
  d <- maui_content_dialog(m)
  if (is.null(d)) return(FALSE)
  bs <- Filter(on_screen, rpa_find_all(d$el, control_type = "Button"))
  buttons <- setdiff(vapply(bs, function(b) info(b)$name, ""), c("Close", "Minimize", "Maximize", ""))
  ans <- cis_choose(ctx, d$text, buttons)
  rpa_click(rpa_find(d$el, name = ans, control_type = "Button", exact = TRUE), method = "mouse")
  cis_note_dialog(ctx, "contentdialog", d$text, ans)
  tryCatch(rpa_wait_for(function() is.null(maui_content_dialog(m)), timeout = 5, label = "dialog to close"),
           error = function(e) NULL)
  TRUE
}

maui_adapter <- function(root, ids = TRUE, rows = FALSE) {
  exe <- file.path(root, "maui", "build", "maui", "CardioSysMaui.exe")
  pos_of <- if (rows) sk_worklist_pos(root) else NULL
  bump <- function(ctx, key, n = 1L) ctx$wk[[key]] <- (ctx$wk[[key]] %||% 0L) + n

  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), stringsAsFactors = FALSE,
                           colClasses = "character")
  cell <- function(s, w) if (nchar(s) >= w) paste0(substr(s, 1, w - 1), " ") else formatC(s, width = -w)
  row_name <- function(p) {
    r <- procs[procs$proc_no == p, , drop = FALSE]
    if (!nrow(r)) return(NA_character_)
    paste0(cell(r$proc_no, 16), cell(r$mrn, 11), cell(r$patient_name, 24), cell(r$procedure, 30),
           cell(r$proc_date, 12), r$cardiologist)
  }

  # Each page has its own status bar; only the one in front is on screen.
  status <- function(m) {
    if (ids) {
      ss <- Filter(on_screen, tryCatch(rpa_find_all(m, automation_id = "StatusText", control_type = "Text"),
                                       error = function(e) list()))
      return(if (length(ss)) info(ss[[1]])$name else "")
    }
    tr <- rpa_inspect_tree(m, max_depth = 12, max_nodes = 1500)
    tr <- tr[tr$control_type == "Text" & tr$bottom > tr$top, , drop = FALSE]
    if (!nrow(tr)) "" else tr$name[which.max(tr$bottom)]
  }
  status_is <- function(m, s) identical(status(m), s)

  list_of <- function(m) {
    if (ids) return(rpa_wait_find(m, automation_id = "ResultsList", control_type = "List", timeout = 5))
    rpa_wait_find(m, control_type = "List", timeout = 5)
  }
  # The row's text inside the list (the list item itself may be named after a MAUI type).
  row_text <- function(l, p) try_find(l, name = row_name(p), control_type = "Text", exact = TRUE)
  tab_item <- function(m, t) {
    el <- try_find(m, name = t, control_type = "TabItem", exact = TRUE)
    if (is.null(el)) el <- try_find(m, name = t, control_type = "ListItem", exact = TRUE)
    el
  }
  home_button <- function(m) {
    if (ids) return(rpa_find(m, automation_id = "HomeButton", control_type = "Button"))
    # No ids: the unnamed button of the command bar (the back button is named "Back").
    bs <- Filter(function(b) { i <- info(b); !nzchar(i$name) && i$right > i$left && on_screen(b) },
                 rpa_find_all(m, control_type = "Button", max_depth = 15))
    if (!length(bs)) stop("no unnamed toolbar button found", call. = FALSE)
    tops <- vapply(bs, function(b) info(b)$top, numeric(1))
    lefts <- vapply(bs, function(b) info(b)$left, numeric(1))
    bs[[order(tops, -lefts)[1]]]
  }
  more_button <- function(m) {
    bs <- Filter(on_screen, rpa_find_all(m, name = "^(More|See more|More options)", control_type = "Button",
                                         regex = TRUE, max_depth = 15))
    if (!length(bs)) stop("no More button in the command bar", call. = FALSE)
    bs[[1]]
  }
  save_as_open <- function(ctx) nrow(save_as_windows(ctx$pid)) > 0

  list_rows <- function(l) {
    li <- info(l)
    tr <- rpa_inspect_tree(l, max_depth = 4, max_nodes = 600)
    r <- tr[tr$control_type == "Text" & grepl("^CP-\\d{4}-\\d+", tr$name) & tr$bottom > tr$top &
              tr$top >= li$top - 1 & tr$bottom <= li$bottom + 1, , drop = FALSE]
    data.frame(key = sub("^(CP-\\d{4}-\\d+).*$", "\\1", r$name), left = r$left, top = r$top,
               right = r$right, bottom = r$bottom, stringsAsFactors = FALSE)
  }
  selected_ok <- function(ctx, m) {
    s <- status(m)
    if (identical(s, paste0("Selected ", ctx$proc, "."))) return(TRUE)
    if (grepl("^Selected ", s)) {
      bump(ctx, "wrong_row")
      stop(sprintf("wrong row selected ('%s')", s), call. = FALSE)
    }
    FALSE
  }
  open_enabled <- function(m) isTRUE(info(rpa_find(m, name = "Open", control_type = "Button", exact = TRUE))$enabled)

  list(
    answer_inpage_fn = maui_answer_dialog,

    launch = function(ctx, root, direct) {
      o <- ctx$opts
      a <- c("--chaos", format(o$chaos), if (!is.na(o$seed)) c("--seed", o$seed), if (isTRUE(o$fast)) "--fast",
             if (!ids) "--no-ids", if (rows) c("--rows", "20000"))
      ctx$wk <- list()
      ctx$launched <- Sys.time()
      rpa_launch(normalizePath(exe, mustWork = TRUE), args = a)
    },

    login = function(ctx) {
      ctx$answer_inpage <- maui_answer_dialog
      w <- rpa_wait_window(cis_signin, timeout = 40)
      ctx$wk$cold_s <- secs(ctx$launched)
      tryCatch(rpa_window_focus(w), error = function(e) NULL)
      cis_login_native(ctx)
    },

    search = function(ctx, proc_no) {
      m <- ctx$main
      ctx$wk$row <- NA_integer_
      cis_step(ctx, "search", function() {
        rpa_type(rpa_wait_find(m, control_type = "Edit", timeout = 5), proc_no)
        rpa_click(rpa_find(m, name = "Search", control_type = "Button", exact = TRUE), method = "mouse")
      }, function() {
        if (ctx$not_found) return(TRUE)
        s <- status(m)
        if (rows) {
          n <- regmatches(s, regexec("^Found at row (\\d+)\\.", s))[[1]]
          if (length(n) == 2L) ctx$wk$row <- as.integer(n[2])
          return(length(n) == 2L)
        }
        identical(s, "1 procedure found. Select it, then Open.") && on_screen(row_text(list_of(m), proc_no))
      })
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      if (rows) {
        cis_step(ctx, "find row", function() {
          l <- list_of(m)
          k <- max(1L, nrow(list_rows(l)))
          target <- ctx$wk$row - 1L
          pct <- 100 * (target - (k - 1) / 2) / (20000 - k)
          rpa_scroll_percent(l, vertical = max(0, min(100, pct)))
          bump(ctx, "scroll_jumps")
          Sys.sleep(0.3)
          r <- sk_scroll_to(ctx, l, target, ctx$proc, function() list_rows(l), pos_of)
          rpa_mouse_click(round(r$left + 60), round((r$top + r$bottom) / 2))
        }, function() selected_ok(ctx, m), timeout = 5)
      } else {
        cis_step(ctx, "select row", function() {
          rpa_click(row_text(list_of(m), ctx$proc), method = "mouse")
        }, function() open_enabled(m), timeout = 5)
      }
      cis_step(ctx, "open", function() {
        rpa_click(rpa_find(m, name = "Open", control_type = "Button", exact = TRUE), method = "mouse")
      }, function() on_screen(tab_item(m, "Summary")) && status_is(m, paste("Record open:", ctx$proc)))
    },

    tab = function(ctx, t) {
      m <- ctx$main
      cis_step(ctx, paste("tab", t), function() {
        el <- NULL
        rpa_wait_for(function() { el <<- tab_item(m, t); on_screen(el) }, timeout = 5, label = paste("tab", t))
        rpa_click(el, method = "mouse")
      }, function() {
        if (t != "Reports") return(TRUE)
        on_screen(try_find(m, name = "Documents", control_type = "Text", exact = TRUE))
      }, timeout = 5)
    },

    export = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "export", function() {
        rpa_click(more_button(m), method = "mouse")
        item <- NULL
        rpa_wait_for(function() {
          item <<- try_find(m, name = "Export PDF...", exact = TRUE)
          on_screen(item)
        }, timeout = 5, label = "overflow menu")
        Sys.sleep(0.3)   # the flyout animates in
        rpa_click(item, method = "mouse")
      }, function() save_as_open(ctx), timeout = 8)
    },

    home = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "home", function() {
        rpa_click(home_button(m), method = "mouse")
      }, function() {
        on_screen(try_find(m, name = "Search", control_type = "Button", exact = TRUE)) &&
          !on_screen(tab_item(m, "Summary"))
      })
    },

    report = function(ctx) {
      wk <- ctx$wk
      cat(sprintf("  maui%s%s: launch to sign-in window %.2f s\n", if (!ids) " --no-ids" else "",
                  if (rows) " --rows 20000" else "", wk$cold_s %||% NA))
      if (rows) cat(sprintf("  20k list: %d ScrollPattern jumps, then %d wheel events (%.0f notches), %d wrong-row selections\n",
                            wk$scroll_jumps %||% 0L, wk$wheel_events %||% 0L, wk$notches %||% 0, wk$wrong_row %||% 0L))
    }
  )
}

# The Blazor Hybrid app: the page is the Electron renderer's DOM, so the CDP adapter
# (electron_adapter) or the UIA one (webview2_uia_adapter) drives it; on top of either, the
# ContentDialogs MAUI draws over the web view are answered through UIA.
maui_blazor_adapter <- function(root, cdp = TRUE, port = 9239L) {
  exe <- file.path(root, "maui", "build", "blazor", "CardioSysMauiBlazor.exe")
  base <- if (cdp) electron_adapter(port = port) else webview2_uia_adapter()
  ad <- base
  ad$launch <- function(ctx, root, direct) {
    o <- ctx$opts
    a <- c(if (cdp) c("--cdp-port", as.character(port)), "--chaos", format(o$chaos),
           if (!is.na(o$seed)) c("--seed", o$seed), if (isTRUE(o$fast)) "--fast")
    ctx$launched <- Sys.time()
    rpa_launch(normalizePath(exe, mustWork = TRUE), args = a)
  }
  ad$login <- function(ctx) {
    w <- rpa_wait_window(cis_signin, timeout = 40)
    ctx$cold_s <- secs(ctx$launched)
    tryCatch(rpa_window_focus(w), error = function(e) NULL)
    if (is.null(ctx$main)) ctx$main <- w
    base$login(ctx)
    page <- ctx$answer_inpage
    ctx$answer_inpage <- function(ctx) maui_answer_dialog(ctx) || (!is.null(page) && isTRUE(page(ctx)))
  }
  ad$report <- function(ctx) {
    cat(sprintf("  maui-blazor%s: launch to sign-in window %.2f s\n", if (cdp) " (CDP)" else " (UIA)", ctx$cold_s %||% NA))
  }
  ad$access_path <- if (cdp) "cdp+uia" else "uia"
  ad
}
