# CardioSys Uno Platform (Uno.Sdk 7), one source built for two heads:
#   - Skia desktop head (net10.0-desktop): one HWND of class UnoPlatformRegularWindow, drawn with
#     Skia; every control exists only as an automation peer Uno publishes for it.
#   - WinAppSDK head (net10.0-windows): real WinUI 3 underneath (WinUIDesktopWin32WindowClass).
# What Uno puts in the robot's way:
#   - The sign-in window is renamed in place ("CardioSys — Sign in" -> "CardioSys — Uno"), same HWND.
#   - Message boxes are ContentDialogs, drawn inside the window: a Window of class "Popup" in the
#     main window's tree, holding the texts and buttons. No #32770; answered here (answer_inpage).
#   - The Actions menu flyout also opens inside the window's tree (no popup HWND).
#   - Export PDF... opens GetSaveFileNameW on the UI thread. On the WinAppSDK head a UIA Invoke
#     on it does not return until the dialog closes, so it is clicked with the mouse (both heads).
#   - --rows 20000: one virtualising ListView. On WinAppSDK, ItemContainerPattern finds and
#     realises the row (rpa_find_item). Uno Skia has no working ItemContainerPattern (it returns
#     nothing), and its mouse wheel moves at most about a screenful per event, so the list is
#     jumped near the row with ScrollPattern (rpa_scroll_percent) and the wheel finishes the
#     approach until the row is realised (sk_scroll_to, in avalonia.R).
#   - --ecg: a drawn ECG strip with no automation peer; export is refused until it has been
#     clicked. It is clicked by position, between its label and the "Documents" heading.
#   - --no-ids drops every AutomationId.
# Both heads log to uno-events.jsonl; the "start" event says which head ran.

uno_adapter <- function(root, head = c("skia", "winappsdk"), ids = TRUE, rows = FALSE, ecg = FALSE) {
  head <- match.arg(head)
  exe <- if (head == "skia") file.path(root, "uno", "CardioSys.Uno", "bin", "Release", "net10.0-desktop", "CardioSys.Uno.exe") else
    file.path(root, "uno", "build", "winappsdk", "CardioSys.Uno.exe")
  prompts <- "^(No procedure found|Record not filled|Unsigned report|Session will expire)"
  pos_of <- if (rows) sk_worklist_pos(root) else NULL
  bump <- function(ctx, key, n = 1L) ctx$wk[[key]] <- (ctx$wk[[key]] %||% 0L) + n
  chrome <- c("Close", "Minimize", "Maximize")

  # The list rows are named by the whole padded line (ProcRow.ToString), built here the same way.
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), stringsAsFactors = FALSE,
                           colClasses = "character")
  cell <- function(s, w) if (nchar(s) >= w) paste0(substr(s, 1, w - 1), " ") else formatC(s, width = -w)
  row_name <- function(p) {
    r <- procs[procs$proc_no == p, , drop = FALSE]
    if (!nrow(r)) return(NA_character_)
    paste0(cell(r$proc_no, 16), cell(r$mrn, 11), cell(r$patient_name, 24), cell(r$procedure, 30),
           cell(r$proc_date, 12), r$cardiologist)
  }

  status <- function(m) {
    if (ids) {
      s <- try_find(m, automation_id = "StatusText", control_type = "Text")
      return(if (is.null(s)) "" else info(s)$name)
    }
    tr <- rpa_inspect_tree(m, max_depth = 5, max_nodes = 800)
    tr <- tr[tr$control_type == "Text" & tr$bottom > tr$top, , drop = FALSE]
    if (!nrow(tr)) "" else tr$name[which.max(tr$bottom)]
  }
  status_is <- function(m, s) identical(status(m), s)

  # The open ContentDialog: a Window of class Popup in the main window's tree (on WinAppSDK an
  # inner Window, the dialog itself, sits inside it). The title can match too ("Unsigned
  # report"), so the longest matching text is the message.
  content_dialog <- function(m) {
    ds <- tryCatch(rpa_find_all(m, control_type = "Window", class_name = "Popup", max_depth = 5),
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
    if (is.null(m) || nrow(save_as_windows(ctx$pid))) return(FALSE)
    d <- content_dialog(m)
    if (is.null(d)) return(FALSE)
    bs <- Filter(on_screen, rpa_find_all(d$el, control_type = "Button"))
    buttons <- setdiff(vapply(bs, function(b) info(b)$name, ""), chrome)
    ans <- cis_choose(ctx, d$text, buttons)
    rpa_click(rpa_find(d$el, name = ans, control_type = "Button", exact = TRUE), method = "mouse")
    cis_note_dialog(ctx, "contentdialog", d$text, ans)
    tryCatch(rpa_wait_for(function() is.null(content_dialog(m)), timeout = 5, label = "dialog to close"),
             error = function(e) NULL)
    TRUE
  }

  list_of <- function(m) {
    if (ids) return(rpa_wait_find(m, automation_id = "ResultsList", control_type = "List", timeout = 5))
    rpa_wait_find(m, control_type = "List", class_name = "ListView", timeout = 5)
  }
  tab_item <- function(m, t) try_find(m, name = t, control_type = "TabItem", exact = TRUE)
  home_button <- function(m) {
    if (ids) return(rpa_find(m, automation_id = "HomeButton", control_type = "Button"))
    bs <- Filter(function(b) { i <- info(b); !nzchar(i$name) && i$right > i$left },
                 rpa_find_all(m, control_type = "Button", max_depth = 5))
    if (!length(bs)) stop("no unnamed toolbar button found", call. = FALSE)
    tops <- vapply(bs, function(b) info(b)$top, numeric(1))
    lefts <- vapply(bs, function(b) info(b)$left, numeric(1))
    bs[[order(tops, lefts)[1]]]
  }
  save_as_open <- function(ctx) nrow(save_as_windows(ctx$pid)) > 0

  # Realised list rows in view (Skia --rows): key = the procedure number at the start of the name.
  list_rows <- function(l) {
    li <- info(l)
    tr <- rpa_inspect_tree(l, max_depth = 1, max_nodes = 400)
    r <- tr[tr$control_type == "ListItem" & tr$bottom > tr$top & tr$top >= li$top - 1 & tr$bottom <= li$bottom + 1, , drop = FALSE]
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

  click_ecg <- function(m) {
    lab <- rpa_wait_find(m, name = "Lead II rhythm strip (review before export)", control_type = "Text",
                         exact = TRUE, timeout = 5)
    docs <- rpa_find(m, name = "Documents", control_type = "Text", exact = TRUE)
    a <- info(lab)
    b <- info(docs)
    if (b$top - a$bottom < 30) stop("no room for the ECG strip between its label and Documents", call. = FALSE)
    rpa_mouse_click(round(a$left + 180), round((a$bottom + b$top) / 2))
  }

  list(
    answer_inpage_fn = answer_inpage,

    launch = function(ctx, root, direct) {
      o <- ctx$opts
      a <- c("--chaos", format(o$chaos), if (!is.na(o$seed)) c("--seed", o$seed), if (isTRUE(o$fast)) "--fast",
             if (!ids) "--no-ids", if (rows) c("--rows", "20000"), if (ecg) "--ecg")
      ctx$wk <- list()
      ctx$launched <- Sys.time()
      rpa_launch(normalizePath(exe, mustWork = TRUE), args = a)
    },

    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      w <- rpa_wait_window(cis_signin, timeout = 40)
      ctx$wk$cold_s <- secs(ctx$launched)
      # A window that was in front when the app started (here the Claude app, once) can keep the
      # foreground, and the click guard then refuses the Log in click. Bring the sign-in forward.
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
        identical(s, "1 procedure found. Select it, then Open.") &&
          on_screen(try_find(list_of(m), name = row_name(proc_no), control_type = "ListItem", exact = TRUE))
      })
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      if (rows && head == "winappsdk") {
        cis_step(ctx, "find row", function() {
          it <- rpa_find_item(list_of(m), row_name(ctx$proc))
          if (is.null(it)) stop("ItemContainerPattern did not find the row", call. = FALSE)
          rpa_scroll_into_view(it)
          Sys.sleep(0.2)
          rpa_click(it, method = "mouse")
        }, function() selected_ok(ctx, m), timeout = 5)
      } else if (rows) {
        cis_step(ctx, "find row", function() {
          l <- list_of(m)
          # Uno Skia caps a wheel event at about a screenful, so 7,000 rows down is 800 wheel
          # events. The list's ScrollPattern does work: jump near the row by percent, then let
          # the wheel finish. The top row at p percent is about p/100 * (rows - rows in view).
          k <- max(1L, nrow(list_rows(l)))
          target <- ctx$wk$row - 1L
          pct <- 100 * (target - (k - 1) / 2) / (20000 - k)
          rpa_scroll_percent(l, vertical = max(0, min(100, pct)))
          bump(ctx, "scroll_jumps")
          Sys.sleep(0.2)
          r <- sk_scroll_to(ctx, l, target, ctx$proc, function() list_rows(l), pos_of)
          rpa_mouse_click(round(r$left + 60), round((r$top + r$bottom) / 2))
        }, function() selected_ok(ctx, m), timeout = 5)
      } else {
        cis_step(ctx, "select row", function() {
          rpa_click(rpa_find(list_of(m), name = row_name(ctx$proc), control_type = "ListItem", exact = TRUE),
                    method = "mouse")
        }, function() open_enabled(m), timeout = 5)
      }
      cis_step(ctx, "open", function() {
        rpa_click(rpa_find(m, name = "Open", control_type = "Button", exact = TRUE), method = "mouse")
      }, function() on_screen(tab_item(m, "Summary")) && status_is(m, paste("Record open:", ctx$proc)))
    },

    tab = function(ctx, t) {
      m <- ctx$main
      cis_step(ctx, paste("tab", t), function() {
        rpa_click(rpa_wait_find(m, name = t, control_type = "TabItem", exact = TRUE, timeout = 5), method = "mouse")
      }, function() {
        if (t != "Reports") return(TRUE)
        on_screen(try_find(m, name = "Documents", control_type = "Text", exact = TRUE))
      }, timeout = 5)
    },

    export = function(ctx) {
      m <- ctx$main
      if (ecg) {
        cis_step(ctx, "review ECG", function() click_ecg(m),
                 function() status_is(m, "ECG strip reviewed."), timeout = 5)
        bump(ctx, "ecg_reviewed")
      }
      cis_step(ctx, "export", function() {
        rpa_click(rpa_find(m, name = "Actions", control_type = "MenuItem", exact = TRUE), method = "mouse")
        item <- NULL
        rpa_wait_for(function() {
          item <<- try_find(m, name = "Export PDF...", control_type = "MenuItem", exact = TRUE)
          on_screen(item)
        }, timeout = 5, label = "Actions menu")
        Sys.sleep(0.3)   # the flyout fades in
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
      cat(sprintf("  uno %s%s%s%s: launch to sign-in window %.2f s\n", head, if (!ids) " --no-ids" else "",
                  if (rows) " --rows 20000" else "", if (ecg) " --ecg" else "", wk$cold_s %||% NA))
      if (rows && head == "skia") {
        cat(sprintf("  20k list: %d ScrollPattern jumps, then %d wheel events (%.0f notches), %d wrong-row selections\n",
                    wk$scroll_jumps %||% 0L, wk$wheel_events %||% 0L, wk$notches %||% 0, wk$wrong_row %||% 0L))
      }
      if (rows && head == "winappsdk") cat(sprintf("  20k list: rows found by ItemContainerPattern; %d wrong-row selections\n",
                                                  wk$wrong_row %||% 0L))
      if (ecg) cat(sprintf("  ECG strip clicked by position (no peer): %d\n", wk$ecg_reviewed %||% 0L))
    }
  )
}
