# CardioSys Avalonia 12 (Skia-drawn, one HWND per top-level window). What Avalonia puts in the
# robot's way:
#   - Message boxes are Avalonia windows of class "Window" titled "CardioSys": no #32770, so
#     cis_answer_native skips them and they are answered here (answer_inpage).
#   - "Record not filled" is an in-window overlay (a Text and Yes/No buttons in the main window).
#   - The DataGrid's rows have no GridPattern, SelectionItem or ItemContainerPattern: a row is
#     selected only by a real mouse click on one of its cells (Custom elements named by value).
#   - Home is an icon-only button with a tooltip and no name.
#   - --no-ids drops every AutomationId; the adapter finds everything by name, type and place.
#   - --rows 20000: one virtualising grid. Only the ~10 rows on screen have peers, and there is
#     no UIA way to bring row 8,242 into view, so the grid is scrolled with the mouse wheel (see
#     sk_scroll_to) until the row is realised, then clicked.
#   - --ecg: a drawn ECG strip with no automation peer at all; export is refused until it has
#     been clicked. It is clicked by position, between the label above it and the "Documents"
#     heading below it.
# The sk_* helpers are shared with the Uno Skia adapter (uno.R).

# Position (0-based) of each row in the apps' --rows worklist: filler rows CP-2025-00001...,
# with the real procedures inserted from row 7,342 on, every 450 rows (both apps build it so).
sk_worklist_pos <- function(root, n = 20000L) {
  d <- utils::read.csv(file.path(root, "data", "procedures.csv"), stringsAsFactors = FALSE,
                       colClasses = "character")
  k <- seq_len(nrow(d)) - 1L
  real <- pmin(7341L + 450L * k, max(0L, n - nrow(d)) + k)
  names(real) <- d$proc_no
  function(key) {
    if (key %in% names(real)) return(unname(real[[key]]))
    m <- regmatches(key, regexec("^CP-2025-(\\d{5})$", key))[[1]]
    if (length(m) != 2L) return(NA_real_)
    f <- as.integer(m[2]) - 1L
    p <- f
    repeat {
      q <- f + sum(real <= p)
      if (q == p) break
      p <- q
    }
    p
  }
}

# Wheel-scroll the list `area` until the row `key` (0-based position `target`) is realised and
# wholly inside the list, and return it as a data.frame row (left, top, right, bottom).
# rows_fn() lists the realised rows in view (key, top, bottom, left, right). The rows scrolled
# per wheel notch is measured as it goes and kept for the next row (ctx$wk$rows_per_notch).
sk_scroll_to <- function(ctx, area, target, key, rows_fn, pos_of, timeout = 60) {
  a <- info(area)
  x <- round((a$left + a$right) / 2)
  y <- round((a$top + a$bottom) / 2)
  rpn <- ctx$wk$rows_per_notch %||% 3
  median_pos <- function(rs) {
    if (!nrow(rs)) return(NA_real_)
    stats::median(vapply(rs$key, pos_of, numeric(1)), na.rm = TRUE)
  }
  t0 <- Sys.time()
  repeat {
    rs <- rows_fn()
    hit <- rs[rs$key == key, , drop = FALSE]
    if (nrow(hit)) {
      ctx$wk$rows_per_notch <- rpn
      return(hit[1, ])
    }
    if (secs(t0) > timeout) {
      stop(sprintf("row %s not reached by the mouse wheel in %.0f s", key, timeout), call. = FALSE)
    }
    p <- median_pos(rs)
    if (is.na(p)) {
      Sys.sleep(0.2)
      next
    }
    # Near the row, at least one notch; when it is in view but cut off, one notch.
    n <- round((target - p) / rpn)
    if (n == 0) n <- sign(target - p)
    n <- max(-400, min(400, n))
    rpa_mouse_move(x, y)
    rpa_mouse_scroll(as.integer(-120 * n))
    ctx$wk$wheel_events <- (ctx$wk$wheel_events %||% 0L) + 1L
    ctx$wk$notches <- (ctx$wk$notches %||% 0) + abs(n)
    Sys.sleep(0.3)
    moved <- median_pos(rows_fn()) - p
    # Some toolkits (Uno Skia) cap one wheel event at about a screenful whatever its delta; a
    # capped move says nothing about rows per notch, so only uncapped moves are measured.
    if (!is.na(moved) && abs(n) >= 3 && moved != 0 && sign(moved) == sign(n) && (abs(n) <= 20 || abs(moved) > 12)) {
      rpn <- abs(moved / n)
    }
  }
}

avalonia_adapter <- function(root, ids = TRUE, rows = FALSE, ecg = FALSE) {
  exe <- file.path(root, "avalonia", "bin", "Release", "net10.0", "CardioSysAvalonia.exe")
  pos_of <- if (rows) sk_worklist_pos(root) else NULL
  bump <- function(ctx, key, n = 1L) ctx$wk[[key]] <- (ctx$wk[[key]] %||% 0L) + n
  chrome <- c("Close", "Minimize", "Maximize", "System")

  status <- function(m) {
    if (ids) {
      s <- try_find(m, automation_id = "StatusText", control_type = "Text")
      return(if (is.null(s)) "" else info(s)$name)
    }
    # No ids: the status bar is the lowest text in the window.
    tr <- rpa_inspect_tree(m, max_depth = 3, max_nodes = 600)
    tr <- tr[tr$control_type == "Text" & tr$bottom > tr$top, , drop = FALSE]
    if (!nrow(tr)) "" else tr$name[which.max(tr$bottom)]
  }
  status_is <- function(m, s) identical(status(m), s)

  # The app's message boxes: top-level Avalonia windows of class "Window" titled "CardioSys".
  msg_window <- function(ctx) {
    w <- tryCatch(rpa_windows(), error = function(e) NULL)
    if (is.null(w) || !any(w$pid == ctx$pid & w$class_name == "Window" & w$name == "CardioSys")) return(NULL)
    tryCatch(rpa_window("^CardioSys$", class_name = "Window", pid = ctx$pid, regex = TRUE), error = function(e) NULL)
  }
  overlay_text <- function(m) {
    t <- try_find(m, name = "^Record not filled", control_type = "Text", regex = TRUE)
    if (on_screen(t)) t else NULL
  }

  answer_inpage <- function(ctx) {
    # Nothing to answer while Save As is up (the shell dialog is handled by cis_save_as).
    if (nrow(save_as_windows(ctx$pid))) return(FALSE)
    d <- msg_window(ctx)
    if (!is.null(d)) {
      tr <- rpa_inspect_tree(d, max_depth = 4)
      texts <- tr$name[tr$control_type == "Text" & nzchar(tr$name) & tr$name != "CardioSys"]
      text <- if (length(texts)) texts[[which.max(nchar(texts))]] else ""
      if (!cis_known_prompt(text)) {
        stop(sprintf("Unknown message box in the app: '%s'; not answering it.", text), call. = FALSE)
      }
      buttons <- unique(tr$name[tr$control_type == "Button" & nzchar(tr$name) & !tr$name %in% chrome])
      ans <- cis_choose(ctx, text, buttons)
      rpa_click(rpa_find(d, name = ans, control_type = "Button", exact = TRUE), method = "mouse")
      cis_note_dialog(ctx, "avalonia-window", text, ans)
      tryCatch(rpa_wait_for(function() is.null(msg_window(ctx)), timeout = 5, label = "message box to close"),
               error = function(e) NULL)
      return(TRUE)
    }
    m <- ctx$main
    if (is.null(m)) return(FALSE)
    t <- overlay_text(m)
    if (is.null(t)) return(FALSE)
    text <- info(t)$name
    ans <- cis_choose(ctx, text, c("Yes", "No"))
    rpa_click(rpa_find(m, name = ans, control_type = "Button", exact = TRUE), method = "mouse")
    cis_note_dialog(ctx, "overlay", text, ans)
    tryCatch(rpa_wait_for(function() is.null(overlay_text(m)), timeout = 5, label = "overlay to close"),
             error = function(e) NULL)
    TRUE
  }

  grid_of <- function(m) rpa_wait_find(m, control_type = "DataGrid", timeout = 5)
  tab_item <- function(m, t) try_find(m, name = t, control_type = "TabItem", exact = TRUE)
  home_button <- function(m) {
    if (ids) return(rpa_find(m, automation_id = "HomeButton", control_type = "Button"))
    # The toolbar's icon buttons have no name; Home is the leftmost.
    bs <- Filter(function(b) { i <- info(b); !nzchar(i$name) && i$right > i$left },
                 rpa_find_all(m, control_type = "Button", max_depth = 2))
    if (!length(bs)) stop("no unnamed toolbar button found", call. = FALSE)
    bs[[which.min(vapply(bs, function(b) info(b)$left, numeric(1)))]]
  }
  save_as_open <- function(ctx) nrow(save_as_windows(ctx$pid)) > 0

  # Realised grid rows in view: each row's procedure-number cell.
  grid_rows <- function(g) {
    tr <- rpa_inspect_tree(g, max_depth = 2, max_nodes = 400)
    hdr <- tr$bottom[tr$control_type == "Header"]
    top <- if (length(hdr)) max(hdr) else info(g)$top
    gi <- info(g)
    c <- tr[tr$depth == 2 & tr$control_type == "Custom" & grepl("^CP-20\\d\\d-\\d+$", tr$name) &
              tr$top >= top - 1 & tr$bottom <= gi$bottom + 1 & tr$bottom > tr$top, , drop = FALSE]
    data.frame(key = c$name, left = c$left, top = c$top, right = c$right, bottom = c$bottom,
               stringsAsFactors = FALSE)
  }

  # Click the procedure-number cell of the row, then check the app selected that row.
  select_row <- function(ctx, m, r) {
    rpa_mouse_click(round((r$left + r$right) / 2), round((r$top + r$bottom) / 2))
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

  click_ecg <- function(ctx, m) {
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
      rpa_wait_window(cis_signin, timeout = 30)
      ctx$wk$cold_s <- secs(ctx$launched)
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
          on_screen(try_find(grid_of(m), name = proc_no, control_type = "Custom", exact = TRUE))
      })
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      if (rows) {
        cis_step(ctx, "find row", function() {
          g <- grid_of(m)
          r <- sk_scroll_to(ctx, g, ctx$wk$row - 1L, ctx$proc, function() grid_rows(g), pos_of)
          select_row(ctx, m, r)
        }, function() selected_ok(ctx, m), timeout = 5)
      } else {
        cis_step(ctx, "select row", function() {
          rpa_click(rpa_find(grid_of(m), name = ctx$proc, control_type = "Custom", exact = TRUE), method = "mouse")
        }, function() isTRUE(info(rpa_find(m, name = "Open", control_type = "Button", exact = TRUE))$enabled),
        timeout = 5)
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
        cis_step(ctx, "review ECG", function() click_ecg(ctx, m),
                 function() status_is(m, "ECG strip reviewed."), timeout = 5)
        bump(ctx, "ecg_reviewed")
      }
      cis_step(ctx, "export", function() {
        rpa_click(rpa_find(m, name = "Actions", control_type = "MenuItem", exact = TRUE), method = "mouse")
        item <- NULL
        # The menu's items open in a popup window; in UIA it may sit under the main window or
        # under the desktop, so both are searched.
        rpa_wait_for(function() {
          item <<- try_find(m, name = "Export PDF...", control_type = "MenuItem", exact = TRUE)
          if (!on_screen(item)) {
            its <- tryCatch(rpa_find_all(NULL, name = "Export PDF...", control_type = "MenuItem", exact = TRUE,
                                         max_depth = 4), error = function(e) list())
            its <- Filter(function(e) on_screen(e) && identical(info(e)$pid, ctx$pid), its)
            item <<- if (length(its)) its[[1]] else NULL
          }
          on_screen(item)
        }, timeout = 5, label = "Actions menu")
        Sys.sleep(0.2)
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
      cat(sprintf("  avalonia%s%s%s: launch to sign-in window %.2f s\n", if (!ids) " --no-ids" else "",
                  if (rows) " --rows 20000" else "", if (ecg) " --ecg" else "", wk$cold_s %||% NA))
      if (rows) {
        cat(sprintf("  20k grid: %d wheel events, %.0f notches (%.1f rows per notch measured), %d wrong-row selections\n",
                    wk$wheel_events %||% 0L, wk$notches %||% 0, wk$rows_per_notch %||% NA, wk$wrong_row %||% 0L))
      }
      if (ecg) cat(sprintf("  ECG strip clicked by position (no peer): %d\n", wk$ecg_reviewed %||% 0L))
    }
  )
}
