# CardioSys Qt 6 Widgets (C++). Qt's own UIA provider (in qwindows.dll) exposes most of it:
#   - AutomationIds are the objectName chain ("QApplication.MainWindow.pages.homePage.procEdit"),
#     so widgets that were given objectNames, as Designer forms always are, can be found by id.
#     The adapter matches the tail of the chain, which stays valid if a parent is renamed.
#   - UIA ClassName is the Qt class ("QMainWindow", "QMessageBox", "QFileDialog"), not the Win32
#     window class, so rpa_windows() reports message boxes as "QMessageBox". The shared dialog
#     code in common.R answers those as well as #32770 ones.
#   - The QTableView's cells are DataItems named after their text; clicking the procedure-number
#     cell selects the row.
#   - The home page drops out of the UIA tree while the record page is shown (QStackedWidget).
#   - Home is an icon-only QToolButton: no UIA name, but it has the "homeButton" id.
#   - Message boxes and the Qt file dialog appear inside the main window's UIA subtree, as in WPF;
#     cis_guard_dialogs() keeps the runner from typing into them.
# The qt-qtdialog variant starts the app with --qt-dialog, so Save As is Qt's own QFileDialog and
# its replace prompt is a QMessageBox captioned "Save report as".

qt_adapter <- function() {
  by_id <- function(m, id, ...) rpa_find(m, automation_id = paste0("\\.", id, "$"), regex = TRUE, ...)

  list(
    login = function(ctx) cis_login_native(ctx),

    search = function(ctx, proc_no) {
      m <- ctx$main
      cis_step(ctx, "search", function() {
        rpa_type(by_id(m, "procEdit", control_type = "Edit"), proc_no)
        rpa_click(by_id(m, "searchButton", control_type = "Button"), method = "mouse")
      }, function() {
        ctx$not_found ||
          on_screen(try_find(m, name = proc_no, control_type = "DataItem", exact = TRUE))
      })
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "open", function() {
        rpa_click(rpa_find(m, name = ctx$proc, control_type = "DataItem", exact = TRUE), method = "mouse")
        btn <- rpa_wait_until_enabled(by_id(m, "openButton", control_type = "Button"), timeout = 5)
        rpa_click(btn, method = "mouse")
      }, function() on_screen(try_find(m, name = "Summary", control_type = "TabItem", exact = TRUE)))
    },

    tab = function(ctx, t) {
      m <- ctx$main
      cis_step(ctx, paste("tab", t), function() {
        rpa_select(rpa_wait_find(m, name = t, control_type = "TabItem", exact = TRUE, timeout = 5))
      }, function() {
        if (t != "Reports") return(TRUE)
        on_screen(try_find(m, automation_id = "\\.documentsList$", control_type = "List", regex = TRUE))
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
        rpa_click(by_id(m, "homeButton", control_type = "Button"), method = "mouse")
      }, function() on_screen(try_find(m, automation_id = "\\.searchButton$", control_type = "Button", regex = TRUE)) &&
        is.null(try_find(m, name = "Summary", control_type = "TabItem", exact = TRUE)))
    }
  )
}
