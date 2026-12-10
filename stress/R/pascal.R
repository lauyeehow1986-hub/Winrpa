# CardioSys Pascal (Lazarus build, and the same source built with Delphi CE).
# What UIA cannot see here, on purpose, because real VCL/LCL apps look like this:
#   - TStringGrid rows: the grid is one childless pane, so the result row is clicked by offset.
#   - TSpeedButton Home / Export PDF: no window handle, so the toolbar pane is clicked by offset.
#   - TEdit boxes have no names, and UIA lists the login edits bottom-up.
# Offsets are the design-time layout (96 dpi) times the scale measured from the Search button.

pascal_adapter <- function() {
  scale <- 1
  px <- function(v) round(v * scale)
  status <- function(m) {
    sb <- rpa_find(m, control_type = "StatusBar")
    tr <- rpa_inspect_tree(sb, max_depth = 1)
    paste(tr$name[-1], collapse = " ")
  }
  childless_panes <- function(m) {
    panes <- rpa_find_all(m, control_type = "Pane")
    keep <- vapply(panes, function(p) on_screen(p) && nrow(rpa_inspect_tree(p, max_depth = 1)) == 1L, logical(1))
    panes[keep]
  }
  toolbar <- function(m) {
    ps <- childless_panes(m)
    ps[[which.min(vapply(ps, function(p) info(p)$top, numeric(1)))]]
  }
  grid <- function(m) {
    ps <- childless_panes(m)
    area <- vapply(ps, function(p) { i <- info(p); (i$right - i$left) * (i$bottom - i$top) }, numeric(1))
    ps[[which.max(area)]]
  }
  click_at <- function(el, dx, dy) {
    i <- info(el)
    rpa_window_focus(ctx_main)
    rpa_mouse_click(i$left + px(dx), i$top + px(dy))
  }
  ctx_main <- NULL

  list(
    login = function(ctx) {
      cis_login_native(ctx)
      ctx_main <<- ctx$main
      s <- info(rpa_find(ctx$main, name = "Search", control_type = "Button", exact = TRUE))
      scale <<- (s$bottom - s$top) / 30
    },

    search = function(ctx, proc_no) {
      m <- ctx$main
      cis_step(ctx, "search", function() {
        rpa_type(rpa_wait_find(m, control_type = "Edit", timeout = 5), proc_no)
        rpa_click(rpa_find(m, name = "Search", control_type = "Button", exact = TRUE), method = "mouse")
      }, function() {
        ctx$not_found ||
          (startsWith(status(m), "1 procedure found") &&
             isTRUE(info(rpa_find(m, name = "Search", control_type = "Button", exact = TRUE))$enabled))
      })
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "open", function() {
        click_at(grid(m), 60, 36) # first data row, under the 24 px header
        btn <- rpa_wait_until_enabled(rpa_find(m, name = "Open", control_type = "Button", exact = TRUE), timeout = 5)
        rpa_click(btn, method = "mouse")
      }, function() on_screen(rpa_find(m, name = "Summary", control_type = "TabItem", exact = TRUE)))
    },

    tab = function(ctx, t) {
      m <- ctx$main
      cis_step(ctx, paste("tab", t), function() {
        rpa_select(rpa_wait_find(m, name = t, control_type = "TabItem", exact = TRUE, timeout = 5))
      }, function() {
        if (t != "Reports") return(TRUE)
        on_screen(rpa_find(m, control_type = "List"))
      }, timeout = 4)
    },

    export = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "export", function() {
        click_at(toolbar(m), 155, 20) # "Export PDF" speed button
      }, function() !is.null(tryCatch(rpa_window("Save report as", class_name = "#32770", pid = ctx$pid),
                                      error = function(e) NULL)), timeout = 8)
    },

    home = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "home", function() {
        click_at(toolbar(m), 51, 20) # "Home" speed button
      }, function() on_screen(rpa_find(m, name = "Search", control_type = "Button", exact = TRUE)))
    }
  )
}
