# CardioSys WPF (.NET 10). UIA sees almost everything, but in the shapes real WPF apps have:
#   - DataGrid rows are named after the row's .NET type ("CardioSysWpf.ProcRow"), and a click on
#     the row's centre lands in the filler past the last column, which selects nothing. The
#     adapter clicks the cell whose name is the procedure number instead.
#   - "Record not filled" is an in-window overlay: plain Text + Buttons inside the main window,
#     no #32770 and no window of its own, so it is answered through ctx$answer_inpage.
#   - Export PDF is only on the Actions menu; its items open in a separate "Popup" window.
#   - Home is an icon-only toolbar button with a tooltip and no UIA name.
#   - Menu popups fade in; a click before the fade ends falls through to the main window.
#   - Owned dialogs (Save As, message boxes) appear *inside* the main window's UIA subtree, so a
#     search scoped to the main window can match a control in the Save As dialog. The runner's
#     cis_guard_dialogs() refuses to type while one is open.
#   - Collapsed views drop out of the UIA tree, so "is it there" checks are real checks.
#   - The window's panels have no automation peers, so the overlay, the Search and Open buttons
#     and the status bar are direct children of the window, and the tabs one level down. Those
#     searches carry max_depth: with --no-virtualize the worklist grid holds about 140,000
#     elements, and an unbounded search for anything that comes after the grid in tree order
#     (Open, the overlay) or is absent (the Summary tab on Home) walks every one of them.

wpf_adapter <- function() {
  overlay_text <- function(m) {
    el <- try_find(m, name = "^Record not filled", control_type = "Text", regex = TRUE, max_depth = 1)
    if (!is.null(el) && on_screen(el)) el else NULL
  }

  answer_inpage <- function(ctx) {
    m <- ctx$main
    if (is.null(m)) return(FALSE)
    el <- overlay_text(m)
    if (is.null(el)) return(FALSE)
    text <- info(el)$name
    ans <- cis_choose(ctx, text, c("Yes", "No"))
    rpa_click(rpa_find(m, name = ans, control_type = "Button", exact = TRUE, max_depth = 1), method = "mouse")
    cis_note_dialog(ctx, "overlay", text, ans)
    rpa_wait_for(function() is.null(overlay_text(m)), timeout = 5, label = "overlay to close")
    TRUE
  }

  search_box <- function(m) rpa_wait_find(m, control_type = "Edit", timeout = 5)

  # The icon-only Home button: the first named-less, enabled Button on the toolbar
  # (the toolbar's own overflow button has an AutomationId, so it is skipped).
  home_button <- function(m) {
    tb <- rpa_find(m, control_type = "ToolBar")
    bs <- Filter(function(b) {
      i <- info(b)
      !nzchar(i$name) && !nzchar(i$automation_id) && isTRUE(i$enabled)
    }, rpa_find_all(tb, control_type = "Button"))
    if (!length(bs)) stop("no enabled icon button on the toolbar", call. = FALSE)
    by_top(bs)[[1]]
  }

  save_as_open <- function(ctx) {
    !is.null(tryCatch(rpa_window("Save report as", class_name = "#32770", pid = ctx$pid),
                      error = function(e) NULL))
  }

  list(
    answer_inpage_fn = answer_inpage,
    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      cis_login_native(ctx)
      cis_fit_to_screen(ctx$main)
    },

    search = function(ctx, proc_no) {
      m <- ctx$main
      cis_step(ctx, "search", function() {
        rpa_type(search_box(m), proc_no)
        rpa_click(rpa_find(m, name = "Search", control_type = "Button", exact = TRUE, max_depth = 1), method = "mouse")
      }, function() {
        ctx$not_found ||
          on_screen(try_find(rpa_find(m, control_type = "DataGrid"), name = proc_no,
                             control_type = "Custom", exact = TRUE))
      })
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "open", function() {
        g <- rpa_find(m, control_type = "DataGrid")
        rpa_click(rpa_find(g, name = ctx$proc, control_type = "Custom", exact = TRUE), method = "mouse")
        btn <- rpa_wait_until_enabled(rpa_find(m, name = "Open", control_type = "Button", exact = TRUE, max_depth = 1), timeout = 5)
        rpa_click(btn, method = "mouse")
      }, function() on_screen(try_find(m, name = "Summary", control_type = "TabItem", exact = TRUE, max_depth = 2)))
    },

    tab = function(ctx, t) {
      m <- ctx$main
      cis_step(ctx, paste("tab", t), function() {
        rpa_select(rpa_wait_find(m, name = t, control_type = "TabItem", exact = TRUE, timeout = 5))
      }, function() {
        if (t != "Reports") return(TRUE)
        on_screen(try_find(m, control_type = "List"))
      }, timeout = 4)
    },

    export = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "export", function() {
        rpa_click(rpa_find(m, name = "Actions", control_type = "MenuItem", exact = TRUE), method = "mouse")
        item <- rpa_wait_find(m, name = "Export PDF...", control_type = "MenuItem", exact = TRUE, timeout = 5)
        # The popup fades in. UIA reports the item, with its final rectangle, about 20 ms after
        # the click, but a mouse click in the first ~200 ms goes through the still-transparent
        # popup to the window below and closes the menu (2 of 5 missed in a probe; 0 of 5
        # after this wait).
        Sys.sleep(0.3)
        rpa_click(item, method = "mouse")
      }, function() save_as_open(ctx), timeout = 8)
    },

    home = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "home", function() {
        rpa_click(home_button(m), method = "mouse")
      }, function() on_screen(try_find(m, name = "Search", control_type = "Button", exact = TRUE, max_depth = 1)) &&
        is.null(try_find(m, name = "Summary", control_type = "TabItem", exact = TRUE, max_depth = 2)))
    }
  )
}

# CardioSys WPF with a 20,000-row worklist (--rows 20000). The worklist grid virtualises its
# rows: GridPattern reports 20,000 rows but only the ~19 on screen exist in the UIA tree, so a
# search by name finds nothing until the row is brought into view. Search reports "Found at row
# N" and neither selects nor scrolls, so the robot has to reach the row and click it itself.
#   route = "item": ItemContainerPattern.FindItemByProperty + VirtualizedItem.Realize, by the
#                   row's name (needs --row-names: rows named after the procedure number).
#   route = "row":  GridPattern.GetItem(N, 1) with N from the status text, for grids whose rows
#                   are named after their .NET type (the WPF default); the cell's name is checked.
# Every click on a row cell carries expect_name, so a held element that now shows another row
# aborts instead of clicking it; the status bar then has to say "Selected <proc>." Once a round
# a held cell is scrolled away and clicked again (the stale-identity probe), and halfway
# through the run the grid is re-sorted by Cardiologist, which moves every row.
# held = "visible": the probe holds the top visible row's first cell (a virtualizing grid has
# about 19 rows in the tree). held = "cell": it holds rpa_grid_cell(grid, 1, 1), for a grid with
# all 20,000 rows realised, where any search over the grid's rows outlasts UIA's timeout.
# read = FALSE skips the full rpa_read_table() at login: on that grid WPF lists every row to
# find each next one, so a whole-grid read would take hours.
# points = TRUE (--no-virtualize): with a record open, the home view and its 20,000 realised rows
# are Collapsed, and WPF then takes about 65 s to list the window's children (or exceeds UIA's
# timeout), so every search scoped to the window stalls. The record view is driven without one:
# the status bar, toolbar and Actions menu are found once at login and held, the tab control
# and the in-window overlay are found with rpa_element_at() at the window's centre, and the
# overlay's buttons by points below its text.
wpf20k_adapter <- function(route = c("item", "row"), held = c("visible", "cell"), read = TRUE,
                           points = FALSE) {
  route <- match.arg(route)
  held_by <- match.arg(held)
  base <- wpf_adapter()
  hold <- new.env()
  status_text <- function(m) {
    sb <- hold$sb %||% try_find(m, control_type = "StatusBar", max_depth = 1)
    t <- if (is.null(sb)) NULL else try_find(sb, control_type = "Text")
    if (is.null(t)) "" else info(t)$name
  }
  grid_of <- function(m) rpa_find(m, control_type = "DataGrid")
  first_cell <- function(row_el) rpa_find_all(row_el, control_type = "Custom")[[1]]
  bump <- function(ctx, key, n = 1L) ctx$wk[[key]] <- (ctx$wk[[key]] %||% 0L) + n

  # Click a row cell and prove, from the app's own status text, that this row got selected.
  # A mismatch is a stale-identity click: it is counted, and the step fails.
  select_cell <- function(ctx, cell, name) {
    m <- ctx$main
    rpa_click(cell, method = "mouse", expect_name = name)
    want <- paste0("Selected ", name, ".")
    ok <- tryCatch({ rpa_wait_for(function() identical(status_text(m), want), timeout = 3, label = want); TRUE },
                   error = function(e) FALSE)
    if (!ok) {
      got <- status_text(m)
      if (startsWith(got, "Selected ")) {
        bump(ctx, "wrong_row")
        stop(sprintf("stale-identity click: asked for %s, the app says '%s'", name, got), call. = FALSE)
      }
      stop(sprintf("no selection after clicking %s (status '%s')", name, got), call. = FALSE)
    }
  }

  # Once a round: hold the top visible cell, scroll far away, click the held element again.
  stale_probe <- function(ctx) {
    m <- ctx$main
    g <- grid_of(m)
    if (held_by == "cell") {
      held <- rpa_grid_cell(g, 1L, 1L)
    } else {
      rows <- rpa_find_all(g, control_type = "DataItem")
      if (!length(rows)) return(invisible())
      held <- first_cell(by_top(rows)[[1]])
    }
    name <- info(held)$name
    away <- if (isTRUE(ctx$wk$far_low)) 20L else 15000L
    ctx$wk$far_low <- !isTRUE(ctx$wk$far_low)
    rpa_grid_cell(g, away, 1)
    bump(ctx, "probes")
    r <- tryCatch({ select_cell(ctx, held, name); "clicked" },
                  winrpa_stale_element = function(e) "refused",
                  error = function(e) if (grepl("^stale-identity", conditionMessage(e))) "wrong" else paste("error:", conditionMessage(e)))
    bump(ctx, paste0("probe_", sub(":.*", "", r)))
    if (!r %in% c("clicked", "refused", "wrong")) message("  stale probe: ", r)
  }

  # Without virtualization the grid's children are its 20,000 realised rows, and listing them
  # passes UIA's timeout. In points mode the grid is the element under the window's centre (on
  # Home) and the header is found by hit tests along the header row, which stays put on scroll.
  header_at <- function(g, col) {
    i <- info(g)
    for (dy in seq(6, 42, by = 6)) for (x in seq(i$left + 8, i$right - 8, by = 20)) {
      h <- at(x, i$top + dy, "HeaderItem")
      if (!is.null(h) && identical(info(h)$name, col)) return(h)
    }
    stop("no column header named ", col, " along the top of the grid")
  }
  sort_by <- function(ctx, col = "Cardiologist") {
    m <- ctx$main
    g <- if (points) { p <- centre(m); at(p[1], p[2], "DataGrid") %||% grid_of(m) } else grid_of(m)
    h <- if (points) header_at(g, col) else
      rpa_find(g, name = col, control_type = "HeaderItem", exact = TRUE, max_depth = 2)
    rpa_click(h, method = "mouse")
    Sys.sleep(0.5)
    ctx$wk$sorted_at <- length(ctx$wk$opened %||% character()) + 1L
    cat(sprintf("  sorted the worklist by %s\n", col))
    if (points) {
      # Unvirtualized, the grid re-lays out all its rows after a sort, and GetItem returns no
      # cell until it has; wait for cell (1, 1) to come back with its text.
      t0 <- Sys.time()
      rpa_wait_for(function() {
        c1 <- tryCatch(rpa_grid_cell(g, 1L, 1L), error = function(e) NULL)
        !is.null(c1) && nzchar(info(c1)$name)
      }, timeout = 300, label = "grid to answer after the sort")
      cat(sprintf("  grid answered %.1f s after the sort\n", as.numeric(difftime(Sys.time(), t0, units = "secs"))))
    }
  }

  read_check <- function(ctx) {
    g <- grid_of(ctx$main)
    t0 <- Sys.time()
    x <- tryCatch(rpa_read_table(g), error = function(e) conditionMessage(e))
    s <- secs(t0)
    if (!is.data.frame(x)) {
      ctx$wk$read <- sprintf("read_table: ERROR after %.0f s: %s", s, x)
    } else {
      procs <- x[[1]]
      real <- sum(startsWith(procs, "CP-2026-"))
      ctx$wk$read <- sprintf(paste("read_table: %d of %d rows in %.0f s (%d batch reads, %d single cells);",
                                   "%d duplicate, %d empty cells, %d CP-2026 rows%s"),
                             nrow(x), attr(x, "grid_rows"), s, attr(x, "pages"), attr(x, "single_cells"),
                             sum(duplicated(procs)), sum(!nzchar(as.matrix(x))), real,
                             if (nrow(x) >= 7342) paste0(", row 7342 = ", procs[7342]) else "")
      ctx$wk$read_ok <- nrow(x) == 20000L && !any(duplicated(procs)) && real == 30L
    }
    cat("  ", ctx$wk$read, "\n", sep = "")
  }

  # ---- points = TRUE: the record view without a search scoped to the window ----
  centre <- function(m) {
    i <- info(m)
    c((i$left + i$right) / 2, (i$top + i$bottom) / 2)
  }
  at <- function(x, y, type = NULL) tryCatch(rpa_element_at(x, y, control_type = type), error = function(e) NULL)
  # In record view the window's centre lies in the open tab page, whose ancestors are its
  # TabItem and the Tab; on Home it lies in the worklist, which has no Tab above it.
  tab_at <- function(m) { p <- centre(m); at(p[1], p[2], "Tab") }
  tab_item <- function(m, name) {
    tb <- tab_at(m)
    if (is.null(tb)) NULL else try_find(tb, name = name, control_type = "TabItem", exact = TRUE, max_depth = 1)
  }
  # The overlay covers the window, so the hit at the centre is either its text or, on the card or
  # the dimmed backdrop (panels without automation peers), the window itself. Only then scan a
  # column of points for the text.
  is_overlay_text <- function(e) {
    i <- info(e)
    identical(i$control_type, "Text") && grepl("^Record not filled", i$name)
  }
  overlay_at <- function(m) {
    p <- centre(m)
    hit <- at(p[1], p[2])
    if (is.null(hit)) return(NULL)
    if (is_overlay_text(hit)) return(hit)
    if (!identical(info(hit)$control_type, "Window")) return(NULL)
    for (dy in seq(-150, 150, by = 6)) {
      e <- at(p[1], p[2] + dy, "Text")
      if (!is.null(e) && is_overlay_text(e)) return(e)
    }
    NULL
  }
  # Yes and No sit right-aligned below the text, across the card's width.
  overlay_button <- function(txt, ans) {
    i <- info(txt)
    for (dy in seq(4, 100, by = 6)) {
      for (x in seq(i$right - 8, i$left + 8, by = -16)) {
        e <- at(x, i$bottom + dy, "Button")
        if (!is.null(e) && identical(info(e)$name, ans)) return(e)
      }
    }
    stop("no button named ", ans, " below the overlay text", call. = FALSE)
  }
  answer_inpage_points <- function(ctx) {
    m <- ctx$main
    if (is.null(m)) return(FALSE)
    el <- overlay_at(m)
    if (is.null(el)) return(FALSE)
    text <- info(el)$name
    ans <- cis_choose(ctx, text, c("Yes", "No"))
    rpa_click(overlay_button(el, ans), method = "mouse")
    cis_note_dialog(ctx, "overlay", text, ans)
    rpa_wait_for(function() is.null(overlay_at(m)), timeout = 5, label = "overlay to close")
    TRUE
  }
  held_home_button <- function() {
    bs <- Filter(function(b) {
      i <- info(b)
      !nzchar(i$name) && !nzchar(i$automation_id) && isTRUE(i$enabled)
    }, rpa_find_all(hold$tb, control_type = "Button"))
    if (!length(bs)) stop("no enabled icon button on the toolbar", call. = FALSE)
    by_top(bs)[[1]]
  }

  ad <- base
  ad$login <- function(ctx) {
    ctx$wk <- new.env()
    # Without virtualization the grid builds all 20,000 rows before the window shows.
    ctx$answer_inpage <- if (points) answer_inpage_points else base$answer_inpage_fn
    cis_login_native(ctx, timeout = 300)
    rpa_wait_for(function() !is.null(try_find(ctx$main, control_type = "DataGrid")), timeout = 30, label = "worklist")
    if (points) {
      # Found on Home, where listing the window is quick, and held for the record view.
      m <- ctx$main
      hold$sb <- rpa_find(m, control_type = "StatusBar", max_depth = 1)
      hold$tb <- rpa_find(m, control_type = "ToolBar", max_depth = 1)
      hold$actions <- rpa_find(m, name = "Actions", control_type = "MenuItem", exact = TRUE, max_depth = 2)
    }
    if (!read) {
      ctx$wk$read <- "read_table: skipped (every row realised; see the report)"
      cat("  ", ctx$wk$read, "\n", sep = "")
    } else if (!nzchar(Sys.getenv("CIS_SKIP_READ"))) {
      read_check(ctx)
    }
  }

  ad$search <- function(ctx, proc_no) {
    m <- ctx$main
    n_done <- length(ctx$wk$opened %||% character())
    if (identical(proc_no, run_list_first(ctx))) {
      ctx$wk$round <- (ctx$wk$round %||% 0L) + 1L
      if (ctx$wk$round == as.integer(Sys.getenv("CIS_SORT_ROUND", "5"))) sort_by(ctx)
      stale_probe(ctx)
    }
    cis_step(ctx, "search", function() {
      rpa_type(rpa_wait_find(m, control_type = "Edit", timeout = 5), proc_no)
      rpa_click(rpa_find(m, name = "Search", control_type = "Button", exact = TRUE, max_depth = 1), method = "mouse")
    }, function() ctx$not_found || startsWith(status_text(m), "Found at row "))
    if (!ctx$not_found) ctx$wk$row <- as.integer(sub("^Found at row ([0-9]+)\\..*", "\\1", status_text(m)))
    !ctx$not_found
  }

  ad$open <- function(ctx) {
    m <- ctx$main
    proc <- ctx$proc
    cis_step(ctx, "open", function() {
      g <- grid_of(m)
      cell <- if (route == "item") {
        row <- rpa_find_item(g, proc)
        if (is.null(row)) stop("FindItemByProperty found no row named ", proc, call. = FALSE)
        bump(ctx, paste0("how_", attr(row, "how")))
        # The row's cells can still carry a recycled container's placeholder names for a moment.
        rpa_wait_find(row, name = proc, control_type = "Custom", exact = TRUE, timeout = 3)
      } else {
        rpa_grid_cell(g, ctx$wk$row, 1)
      }
      select_cell(ctx, cell, proc)
      btn <- rpa_wait_until_enabled(rpa_find(m, name = "Open", control_type = "Button", exact = TRUE, max_depth = 1), timeout = 5)
      rpa_click(btn, method = "mouse")
    }, function() identical(status_text(m), paste0("Record open: ", proc)) &&
      on_screen(if (points) tab_item(m, "Summary") else
        try_find(m, name = "Summary", control_type = "TabItem", exact = TRUE, max_depth = 2)))
    ctx$wk$opened <- c(ctx$wk$opened, proc)
  }

  if (points) {
    ad$tab <- function(ctx, t) {
      m <- ctx$main
      cis_step(ctx, paste("tab", t), function() {
        it <- NULL
        rpa_wait_for(function() !is.null(it <<- tab_item(m, t)), timeout = 5, label = paste("tab", t))
        rpa_select(it)
      }, function() {
        if (t != "Reports") return(TRUE)
        tb <- tab_at(m)
        !is.null(tb) && on_screen(try_find(tb, control_type = "List"))
      }, timeout = 4)
    }
    ad$export <- function(ctx) {
      cis_step(ctx, "export", function() {
        rpa_click(hold$actions, method = "mouse")
        item <- rpa_wait_find(hold$actions, name = "Export PDF...", control_type = "MenuItem", exact = TRUE, timeout = 5)
        Sys.sleep(0.3)  # the popup fades in; see the base adapter
        rpa_click(item, method = "mouse")
      }, function() !is.null(tryCatch(rpa_window("Save report as", class_name = "#32770", pid = ctx$pid),
                                      error = function(e) NULL)), timeout = 8)
    }
    ad$home <- function(ctx) {
      m <- ctx$main
      cis_step(ctx, "home", function() {
        rpa_click(held_home_button(), method = "mouse")
      }, function() identical(status_text(m), "Ready. Enter a procedure number.") && is.null(tab_at(m)))
    }
  }

  ad$report <- function(ctx) {
    wk <- ctx$wk
    if (is.null(wk)) return(invisible())
    g <- function(k) wk[[k]] %||% 0L
    how <- grep("^how_", ls(wk), value = TRUE)
    cat(sprintf("  route %s; opens %d; wrong-row clicks %d; held-element probes %d (clicked right row %d, refused %d, wrong row %d)%s\n",
                route, length(wk$opened %||% character()), g("wrong_row") - g("probe_wrong"), g("probes"),
                g("probe_clicked"), g("probe_refused"), g("probe_wrong"),
                if (length(how)) paste0("; found ", paste(sprintf("%s x%d", sub("^how_", "", how), vapply(how, g, 0L)), collapse = ", ")) else ""))
    if (!is.null(wk$read)) cat("  ", wk$read, "\n", sep = "")
    writeLines(c(wk$read %||% "read_table: skipped",
                 sprintf("wrong_row=%d probes=%d probe_clicked=%d probe_refused=%d probe_wrong=%d sorted_at=%s",
                         g("wrong_row") - g("probe_wrong"), g("probes"), g("probe_clicked"), g("probe_refused"), g("probe_wrong"),
                         wk$sorted_at %||% "never")),
               file.path(ctx$out_dir, "worklist.txt"))
  }
  ad
}

run_list_first <- function(ctx) ctx$run_first %||% "CP-2026-0001"
