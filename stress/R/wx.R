# CardioSys wxPython (wxWidgets 3.3 on wxMSW). wxMSW is a thin layer over Win32 controls, so
# UI Automation sees the native controls with the providers Windows gives them:
#   - the sign-in dialog's Edits, the "Log in" Button, the menu bar (MenuItems File / Actions;
#     the popup is a #32768 menu), the tool bar buttons (named from their short help: "Home",
#     "Refresh", "Print"), the Notebook's TabItems, the status bar;
#   - the procedure Edit is named "Procedure no." from the label before it (Win32 labelling);
#   - wx.ListCtrl is a SysListView32: each result row is a ListItem named by its first column;
#   - wx.MessageDialog is a #32770 and wx.FileDialog the shell's Save As, so the shared code
#     answers them. Automation ids are negative numbers (-319xx) assigned at run time: not used.
# One wxMSW quirk the app works around: a notebook page selected through UIA (no mouse) makes
# EVT_NOTEBOOK_PAGE_CHANGING report the tab under the mouse pointer, so the app vetoes with
# PAGE_CHANGED instead.
#
# grid = TRUE is the --grid build: results in a wx.grid.Grid, which wxWidgets draws itself.
# wx 3.3 gives it a UIA provider of its own, but a thin one: a Table "grid" whose DataItems have
# no bounds and no patterns, and names that only make sense in a tree walk ("Row 1, Column
# Procedure no.: CP-2026-0001", then "Column MRN: M5144193", ...). rpa_find() on a DataItem
# returns a dead element. So the results are read back from rpa_inspect_tree() names, and the
# row is selected with a mouse click on the grid window's first row.

wx_adapter <- function(root, grid = FALSE) {
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")
  # Grid read-back: the DataItem names under the grid Table, from a tree walk.
  grid_names <- function(m) {
    t <- tryCatch(rpa_find(m, name = "grid", control_type = "Table"), error = function(e) NULL)
    if (is.null(t)) return(character())
    tr <- tryCatch(as.data.frame(rpa_inspect_tree(t, max_depth = 3, max_nodes = 200)), error = function(e) NULL)
    if (is.null(tr) || !nrow(tr)) return(character())
    tr$name[tr$control_type == "DataItem"]
  }
  shows <- function(m, proc_no) {
    if (!grid) return(on_screen(try_find(m, name = proc_no, control_type = "ListItem", exact = TRUE)))
    any(grepl(paste0(":\\s*", proc_no, "$"), grid_names(m)))
  }
  select_row <- function(m, proc_no) {
    if (!grid) {
      rpa_click(rpa_find(m, name = proc_no, control_type = "ListItem", exact = TRUE), method = "mouse")
      return(invisible())
    }
    # The grid window under the column labels; one result, so its first row.
    gw <- rpa_find(rpa_find(m, name = "grid", control_type = "Table"), name = "GridWindow", control_type = "Pane")
    i <- info(gw)
    rpa_mouse_click(i$left + 60L, i$top + 10L)
  }

  list(
    access_path = if (grid) "uia+tree-walk+mouse" else "uia",

    login = function(ctx) cis_login_native(ctx),

    search = function(ctx, proc_no) {
      m <- ctx$main
      cis_step(ctx, "search", function() {
        rpa_type(rpa_find(m, name = "Procedure no.", control_type = "Edit", exact = TRUE), proc_no)
        rpa_click(rpa_find(m, name = "Search", control_type = "Button", exact = TRUE), method = "mouse")
      }, function() ctx$not_found || shows(m, proc_no))
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "open", function() {
        select_row(m, ctx$proc)
        btn <- rpa_wait_until_enabled(rpa_find(m, name = "Open", control_type = "Button", exact = TRUE), timeout = 5)
        rpa_click(btn, method = "mouse")
      }, function() on_screen(try_find(m, name = "Summary", control_type = "TabItem", exact = TRUE)))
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
        rpa_click(item, method = "mouse")
      }, function() !is.null(save_as_window(ctx$pid)), timeout = 8)
    },

    home = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "home", function() {
        rpa_click(rpa_find(rpa_find(m, control_type = "ToolBar"), name = "Home", control_type = "Button", exact = TRUE),
                  method = "mouse")
      }, function() on_screen(try_find(m, name = "Search", control_type = "Button", exact = TRUE)) &&
        is.null(try_find(m, name = "Summary", control_type = "TabItem", exact = TRUE)))
    },

    # The grid build's read-back: after a search the grid's own cells must hold the record.
    verify = if (grid) function(ctx, step) {
      if (step != "search" || ctx$not_found) return(invisible(TRUE))
      n <- grid_names(ctx$main)
      r <- procs[procs$proc_no == ctx$proc, , drop = FALSE]
      want <- c(paste0(":\\s*", ctx$proc, "$"), if (nrow(r)) paste0("^Column MRN:\\s*", r$mrn, "$"))
      if (!all(vapply(want, function(rx) any(grepl(rx, n)), logical(1))))
        stop(sprintf("grid does not show %s (cells: %s)", ctx$proc, paste(head(n, 6), collapse = " | ")), call. = FALSE)
      invisible(TRUE)
    }
  )
}
