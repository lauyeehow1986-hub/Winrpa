# CardioSys WinForms (one source, three builds: net48, net48-legacy, net10; see winforms/build.cmd).
# The controls carry their Name as the UIA AutomationId (procBox, searchButton, openButton,
# worklistGrid, recordView, recordHeader, recordTabs, homeButton, reportMenu, documentsList).
#
# The worklist is a 10,000-row DataGridView, and that sets the rules here:
#   - Any search whose scope contains the grid visits its 10,000 rows and 60,000 cells: about
#     3 s per find. A regex find (which filters every node in R) ran past 2 minutes.
#   - On the .NET Framework 4.8 builds, UIA access to cells (a cell-name search scoped to the
#     grid, a tree walk over its rows, GridPattern.GetItem) made the app die with a
#     StackOverflowException. On .NET 10 the same grid serves any cell instantly through
#     rpa_grid_cell().
# So the adapter looks the home-view controls up once, after login, inside the panes and bars
# that don't hold the grid, and keeps the elements. A desktop-wide search would walk the grid
# too, so the Report drop-down is found as its own top-level window. Only the net10 variants
# read the grid: search is checked by the cell value, and winforms-noscroll has to scroll the
# selected row into view before clicking it. On net48 the search is checked by the record
# header after Open.
#   - procBox is a MaskedTextBox (\C\P-0000-0000): typed with keystrokes, then read back.
#   - Export PDF is a ToolStrip drop-down item; Home is an icon-only ToolStrip button with no
#     UIA name or AutomationId.
#   - Warnings are MessageBoxes and Save As is the shell dialog; common.R handles both.

winforms_adapter <- function(root, cells = FALSE) {
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")

  # Look a control up once and keep it. `where` returns the scope to search in.
  ui <- function(ctx, key, where, ...) {
    el <- ctx$ui[[key]]
    if (is.null(el)) {
      el <- rpa_find(where(), ...)
      ctx$ui[[key]] <- el
    }
    el
  }
  home_view <- function(ctx) ui(ctx, "home_view", function() ctx$main, automation_id = "homeView", max_depth = 1)
  # A control in one of the panes directly under homeView other than the grid.
  in_panes <- function(ctx, id) ui(ctx, id, function() {
    for (p in rpa_find_all(home_view(ctx), control_type = "Pane", max_depth = 1)) {
      if (identical(info(p)$automation_id, "homeView")) next
      if (!is.null(try_find(p, automation_id = id))) return(p)
    }
    stop(sprintf("no pane under homeView holds '%s'", id), call. = FALSE)
  }, automation_id = id)
  # ToolStrip items are not controls, so they carry no AutomationId (on .NET 4.8 or 10), and
  # the icon-only Home button has no name either: it is the bar's one unnamed button.
  # With the legacy accessibility switches on, the Report drop-down is a MenuItem (its items
  # listed as its children) rather than a Button, so match it by name whatever its type.
  tool <- function(ctx, key) {
    if (is.null(ctx$ui[[key]])) {
      ts <- rpa_find(ctx$main, automation_id = "mainToolStrip", max_depth = 1)
      kids <- rpa_find_all(ts, max_depth = 1)
      ki <- lapply(kids, info)
      nm <- vapply(ki, function(i) i$name, "")
      ty <- vapply(ki, function(i) i$control_type, "")
      hit <- if (key == "homeButton") which(nm == "" & ty == "Button") else
        which(nm == "Report" & ty %in% c("Button", "MenuItem"))
      if (length(hit) != 1)
        stop(sprintf("toolstrip items: %s", paste0(ty, " '", nm, "'", collapse = ", ")), call. = FALSE)
      ctx$ui[[key]] <- kids[[hit]]
    }
    ctx$ui[[key]]
  }
  status <- function(ctx) {
    sb <- ui(ctx, "statusbar", function() ctx$main, control_type = "StatusBar", max_depth = 1)
    info(rpa_find(sb, control_type = "Text", max_depth = 1))$name
  }
  found_row <- function(ctx) {
    s <- status(ctx)
    if (!grepl("^Found at row \\d+", s)) return(NA_integer_)
    as.integer(sub("^Found at row (\\d+).*", "\\1", s))
  }
  # The record view is hidden (so absent from the tree) on the home view; look it up fresh.
  record_view <- function(ctx) {
    rv <- try_find(ctx$main, automation_id = "recordView", max_depth = 1)
    if (!is.null(rv) && on_screen(rv)) rv else NULL
  }
  header <- function(ctx) {
    rv <- record_view(ctx)
    if (is.null(rv)) return("")
    info(rpa_find(rv, automation_id = "recordHeader", max_depth = 1))$name
  }
  visible_in <- function(el, box) {
    i <- info(el); b <- info(box)
    !isTRUE(i$is_offscreen) && i$top >= b$top && i$bottom <= b$bottom && i$bottom > i$top
  }
  # The drop-down opened from the Report button: a top-level window of the app's own. With the
  # legacy switches the items are children of the Report MenuItem instead; they have no bounds
  # until the drop-down is open.
  dropdown_item <- function(ctx, name) {
    if (identical(info(ctx$ui$reportMenu)$control_type, "MenuItem")) {
      it <- try_find(ctx$ui$reportMenu, name = name, control_type = "MenuItem", exact = TRUE, max_depth = 1)
      if (!is.null(it) && info(it)$right > info(it)$left) return(it)
      return(NULL)
    }
    w <- rpa_windows()
    w <- w[w$pid == ctx$pid & !w$name %in% cis_titles[[ctx$app]] &
             grepl("^WindowsForms10\\.Window", w$class_name), , drop = FALSE]
    for (i in seq_len(nrow(w))) {
      d <- tryCatch(rpa_window(title = w$name[i], class_name = w$class_name[i], pid = ctx$pid),
                    error = function(e) NULL)
      if (is.null(d)) next
      it <- try_find(d, name = name, control_type = "MenuItem", exact = TRUE)
      if (!is.null(it)) return(it)
    }
    NULL
  }

  list(
    access_path = if (cells) "uia+grid_cell" else "uia, no cell access",

    login = function(ctx) {
      cis_login_native(ctx)
      ctx$ui <- list()
      t0 <- Sys.time()
      for (id in c("procBox", "searchButton", "openButton")) in_panes(ctx, id)
      tool(ctx, "homeButton"); tool(ctx, "reportMenu"); status(ctx)
      if (cells) ctx$ui$grid <- rpa_find(home_view(ctx), automation_id = "worklistGrid", max_depth = 1)
      cat(sprintf("  controls looked up in %.1f s\n", secs(t0)))
    },

    search = function(ctx, proc_no) {
      cis_step(ctx, "search", function() {
        pb <- ctx$ui$procBox
        # Clear the box first. A MaskedTextBox whose mask is full (after "No procedure found" it
        # still holds CP-2026-9999) rejects every further keystroke, so typing alone changes nothing.
        rpa_click(pb, method = "mouse")
        rpa_key_chord(c("ctrl", "a"))
        rpa_key_chord("delete")
        rpa_type(pb, proc_no, mode = "unicode")
        got <- rpa_get_value(pb)
        if (!identical(got, proc_no)) stop(sprintf("procBox reads '%s' after typing", got), call. = FALSE)
        rpa_click(ctx$ui$searchButton, method = "mouse")
      }, function() ctx$not_found || !is.na(found_row(ctx)))
      !ctx$not_found
    },

    verify = function(ctx, step) {
      r <- procs[procs$proc_no == ctx$proc, , drop = FALSE]
      if (step == "search" && cells) {
        # The selected row's procedure-number cell must hold the number searched for.
        n <- found_row(ctx)
        cell <- rpa_grid_cell(ctx$ui$grid, n, "Procedure no.")
        if (is.null(cell)) stop(sprintf("grid has no cell for row %d", n), call. = FALSE)
        v <- rpa_get_value(cell)
        if (!identical(v, ctx$proc)) stop(sprintf("row %d holds '%s', not %s", n, v, ctx$proc), call. = FALSE)
        if (!visible_in(cell, ctx$ui$grid)) {
          # DataGridView cells have no ScrollItemPattern; winrpa falls back to MSAA accSelect.
          how <- attr(rpa_scroll_into_view(cell), "scroll_method")
          rpa_wait_for(function() if (visible_in(cell, ctx$ui$grid)) TRUE, timeout = 3,
                       interval = 0.05, label = "selected row scrolled into view")
          cat(sprintf("    row %d scrolled into view (%s)\n", n, how))
        }
        ctx$cell <- cell
      } else if (step == "open" && nrow(r)) {
        h <- header(ctx)
        if (!grepl(ctx$proc, h, fixed = TRUE) || !grepl(r$patient_name, h, fixed = TRUE)) {
          stop(sprintf("record header reads '%s', expected %s / %s", h, r$patient_name, ctx$proc), call. = FALSE)
        }
      }
      invisible(TRUE)
    },

    open = function(ctx) {
      cis_step(ctx, "open", function() {
        if (!is.null(ctx$cell)) rpa_click(ctx$cell, method = "mouse")
        btn <- rpa_wait_until_enabled(ctx$ui$openButton, timeout = 5)
        rpa_click(btn, method = "mouse")
      }, function() grepl(ctx$proc, header(ctx), fixed = TRUE))
      ctx$cell <- NULL
    },

    tab = function(ctx, t) {
      cis_step(ctx, paste("tab", t), function() {
        tabs <- rpa_find(record_view(ctx), automation_id = "recordTabs", max_depth = 1)
        rpa_select(rpa_find(tabs, name = t, control_type = "TabItem", exact = TRUE, max_depth = 1))
      }, function() {
        if (t != "Reports") return(TRUE)
        on_screen(try_find(record_view(ctx), automation_id = "documentsList"))
      }, timeout = 4)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        rpa_click(ctx$ui$reportMenu, method = "mouse")
        it <- rpa_wait_for(function() dropdown_item(ctx, "Export PDF..."), timeout = 5,
                           interval = 0.05, label = "Export PDF... menu item")
        rpa_click(it, method = "mouse")
      }, function() !is.null(save_as_window(ctx$pid)), timeout = 8)
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        rpa_click(ctx$ui$homeButton, method = "mouse")
      }, function() is.null(record_view(ctx)) && on_screen(ctx$ui$searchButton))
    }
  )
}

# CardioSys AxHost (stress/axhost): the net48 build, 32-bit, with a sixth tab that hosts the
# Windows Media Player ActiveX control. UIA shows the hosted control as one pane with no
# children and no patterns: its buttons are reachable only through MSAA's *window* object
# (OBJID_WINDOW), while UIA's proxy asks for the client object, which says it has none.
# So Play is pressed by its place in the pane, after checking that the point belongs to the
# player, and the player's own status line is read back by OCR. The app logs the control's
# PlayStateChange, which checks both independently.
axhost_adapter <- function(root) {
  ad <- winforms_adapter(root)
  ad$access_path <- "uia, hosted control by position+ocr"
  top <- function(el, ...) rpa_find(el, ..., max_depth = 1)
  player <- function(ctx) {
    tabs <- top(top(ctx$main, automation_id = "recordView"), automation_id = "recordTabs")
    # A search starts with the element itself, and the page is a Pane too, so go by class. The
    # player's name is no help: WinForms names a control after the label before it ("Signed").
    for (p in rpa_find_all(top(tabs, automation_id = "tabAngiogram"), control_type = "Pane", max_depth = 1)) {
      if (startsWith(info(p)$class_name, "ATL:")) return(p)
    }
    stop("the Angiogram page holds no ActiveX control", call. = FALSE)
  }
  says <- function(ctx, i) {
    t0 <- Sys.time()
    w <- rpa_ocr(region = c(i$left, i$bottom - 64, 400, 24), scale = 2)
    ctx$ocr_ms <- c(ctx$ocr_ms, 1000 * secs(t0))
    paste(w$text, collapse = " ")
  }

  login <- ad$login
  ad$login <- function(ctx) {
    ctx$wk <- new.env()
    ctx$wk$started <- Sys.time(); ctx$wk$plays <- character()
    login(ctx)
  }

  open <- ad$open
  ad$open <- function(ctx) {
    open(ctx)
    ad$tab(ctx, "Angiogram")
    cis_step(ctx, "play angiogram", function() {
      i <- info(player(ctx))
      # Pressing the button again would pause it.
      if (startsWith(says(ctx, i), "Playing")) return(invisible())
      x <- i$left + 17L; y <- i$bottom - 17L
      at <- info(rpa_element_at(x, y))
      if (!identical(at$hwnd, i$hwnd)) {
        stop(sprintf("'%s' covers the Play button", if (nzchar(at$name)) at$name else at$class_name), call. = FALSE)
      }
      rpa_mouse_click(x, y)
    }, function() startsWith(says(ctx, info(player(ctx))), "Playing"), timeout = 5)
    ctx$wk$plays <- c(ctx$wk$plays, ctx$proc)
  }

  ad$report <- function(ctx) {
    if (is.null(ctx$wk)) return(invisible())
    ev <- cis_events(ctx$kind, ctx$wk$started)
    seen <- if ("state" %in% names(ev)) ev$proc_no[ev$event == "angiogram" & ev$state %in% "playing"] else character()
    out <- sprintf("angiograms played: %d by the runner, %d by the player's own log, %d procedures differ",
                   length(ctx$wk$plays), length(seen),
                   length(union(setdiff(ctx$wk$plays, seen), setdiff(seen, ctx$wk$plays))))
    cat("  ", out, "\n", sep = "")
    writeLines(out, file.path(ctx$out_dir, "angiogram.txt"))
  }
  ad
}
