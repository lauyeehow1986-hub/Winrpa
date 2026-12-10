# CardioSys Win32: every control has a window handle and a control id, so UIA sees it all.
# The traps here are behavioural: SendMessage-based patterns block while a message box is up,
# and the dialogs are owned windows rather than desktop children.

win32_adapter <- function() list(
  login = function(ctx) cis_login_native(ctx),

  search = function(ctx, proc_no) {
    m <- ctx$main
    cis_step(ctx, "search", function() {
      rpa_type(rpa_wait_find(m, automation_id = "201", control_type = "Edit", timeout = 5), proc_no)
      rpa_click(rpa_find(m, name = "Search", control_type = "Button", exact = TRUE), method = "mouse")
    }, function() ctx$not_found || !is.null(try_find(m, name = proc_no, control_type = "ListItem", exact = TRUE)))
    !ctx$not_found
  },

  open = function(ctx) {
    m <- ctx$main
    cis_step(ctx, "open", function() {
      rpa_click(rpa_find(m, name = ctx$proc, control_type = "ListItem", exact = TRUE))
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
      on_screen(rpa_find(m, name = "Catheterisation report", control_type = "ListItem", exact = TRUE))
    }, timeout = 4)
  },

  export = function(ctx) {
    m <- ctx$main
    cis_step(ctx, "export", function() {
      rpa_click(rpa_find(m, name = "Export PDF", exact = TRUE), method = "mouse")
    }, function() !is.null(tryCatch(rpa_window("Save report as", class_name = "#32770", pid = ctx$pid),
                                    error = function(e) NULL)), timeout = 8)
  },

  home = function(ctx) {
    m <- ctx$main
    cis_step(ctx, "home", function() {
      rpa_click(rpa_find(m, name = "⌂ Home", exact = TRUE), method = "mouse")
    }, function() on_screen(rpa_find(m, automation_id = "201", control_type = "Edit")) &&
      !on_screen(try_find(m, name = "Summary", control_type = "TabItem", exact = TRUE)))
  }
)
