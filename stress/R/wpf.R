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

wpf_adapter <- function() {
  overlay_text <- function(m) {
    el <- try_find(m, name = "^Record not filled", control_type = "Text", regex = TRUE)
    if (!is.null(el) && on_screen(el)) el else NULL
  }

  answer_inpage <- function(ctx) {
    m <- ctx$main
    if (is.null(m)) return(FALSE)
    el <- overlay_text(m)
    if (is.null(el)) return(FALSE)
    text <- info(el)$name
    ans <- cis_choose(ctx, text, c("Yes", "No"))
    rpa_click(rpa_find(m, name = ans, control_type = "Button", exact = TRUE), method = "mouse")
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
    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      cis_login_native(ctx)
    },

    search = function(ctx, proc_no) {
      m <- ctx$main
      cis_step(ctx, "search", function() {
        rpa_type(search_box(m), proc_no)
        rpa_click(rpa_find(m, name = "Search", control_type = "Button", exact = TRUE), method = "mouse")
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
      }, function() on_screen(try_find(m, name = "Search", control_type = "Button", exact = TRUE)) &&
        is.null(try_find(m, name = "Summary", control_type = "TabItem", exact = TRUE)))
    }
  )
}
