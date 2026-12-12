# CardioSys WebView2: a WinForms host around Edge WebView2, rendering the same page as the
# Electron build. Two ways to drive it:
#   - "webview2": over CDP. The shortcut passes --cdp-port 9234, which the host forwards to
#     WebView2 as --remote-debugging-port, so electron_adapter(port = 9234) drives it unchanged.
#   - "webview2-uia": no CDP, the way a robot sees a WebView2 app it did not launch itself. The
#     page is reached through UIA and clicked with the real mouse (webview2_uia_adapter below).
# What is different from the Electron build when driven through UIA:
#   - Every page element belongs to an msedgewebview2.exe process, but the window it is drawn in
#     belongs to CardioSysWebView2.exe. winrpa's covered-window check used to compare only the
#     top-level window's process, so every mouse click on the page was refused as "covered by
#     CardioSys"; it now accepts a window whose parent chain includes the target's process.
#   - Chromium gives DOM ids to UIA as AutomationId, so fixed ids (#user, #proc-input) are good
#     selectors; the buttons with regenerated ids are found by name instead.
#   - Table cells are DataItem elements named by their text (no Text child), so the result row
#     is found and clicked through the cell holding the procedure number.
#   - Hidden views (display: none) drop out of the UIA tree, so "is it there" checks are real.
#   - The in-page modal (role="dialog") is a UIA *Window* named by its text, with no HWND and no
#     #32770 class; its plain <div>/<p> wrappers are pruned from the tree, so only the dialog's
#     own id ("modal") is usable. It is searched for inside the page's Document element, so the
#     search cannot reach the OK button of a native message box in the same window subtree.
# host = "qt" drives the same page in a Qt WebEngine view (PySide's cardiosys_qtweb.py). Qt
# bridges Chromium's tree into UIA itself, with three differences:
#   - the page is a Document under the QWebEngineView, not a "RootWebArea" element;
#   - AutomationIds are Qt-style chains ("...QWebEngineView.QObject.view-login.QObject.user"):
#     a DOM id is the last link, so ids are matched by their tail;
#   - #proc-input has no id in its chain at all, so it is found by its label, "Procedure no.".

webview2_uia_adapter <- function(host = c("webview2", "qt")) {
  qt <- match.arg(host) == "qt"
  doc <- function(ctx) {
    if (is.null(ctx$doc)) ctx$doc <- if (qt) rpa_wait_find(ctx$main, control_type = "Document", timeout = 10)
                                     else rpa_wait_find(ctx$main, automation_id = "RootWebArea", timeout = 10)
    ctx$doc
  }
  # DOM id -> selector arguments for rpa_find / try_find.
  id <- function(x) if (qt) list(automation_id = sprintf("\\.%s$", x), regex = TRUE) else list(automation_id = x)
  by_id <- function(parent, x, ...) do.call(rpa_find, c(list(parent), id(x), list(...)))
  proc_input <- function(ctx) {
    if (qt) rpa_find(doc(ctx), name = "Procedure no.", control_type = "Edit", exact = TRUE)
    else rpa_find(doc(ctx), automation_id = "proc-input")
  }
  proc_shown <- function(ctx) on_screen(tryCatch(proc_input(ctx), error = function(e) NULL))
  shown <- function(ctx, ...) {
    el <- try_find(doc(ctx), ...)
    !is.null(el) && on_screen(el)
  }
  click <- function(el) rpa_click(el, method = "mouse")
  button <- function(ctx, name) rpa_wait_find(doc(ctx), name = name, control_type = "Button", exact = TRUE, timeout = 5)

  answer_inpage <- function(ctx) {
    if (is.null(ctx$main)) return(FALSE)
    box <- tryCatch(by_id(doc(ctx), "modal", control_type = "Window"), error = function(e) NULL)
    if (is.null(box) || !on_screen(box)) return(FALSE)
    text <- info(box)$name
    btns <- rpa_find_all(box, control_type = "Button")
    names <- vapply(btns, function(b) info(b)$name, character(1))
    ans <- cis_choose(ctx, text, names)
    click(btns[[match(ans, names)]])
    cis_note_dialog(ctx, "in-page", text, ans)
    rpa_wait_for(function() !on_screen(tryCatch(by_id(doc(ctx), "modal", control_type = "Window"), error = function(e) NULL)), timeout = 5, label = "in-page modal to close")
    TRUE
  }

  # Each record page has one marker that only its own tab panel shows.
  tab_marker <- c(Summary = "Date of birth", Procedure = "Contrast volume", Haemodynamics = "Cardiac output",
                  Medications = "Allergy status", Reports = "Export PDF")

  list(
    login = function(ctx) {
      w <- rpa_wait_window(cis_signin, timeout = 40)
      ctx$pid <- info(w)$pid
      cis_check_sandbox(ctx$pid)
      cis_close_explorer(ctx)
      ctx$answer_inpage <- answer_inpage
      user <- rpa_wait_for(function() tryCatch(by_id(w, "user"), error = function(e) NULL), timeout = 20, label = "user box")
      rpa_type(user, "cardio1")
      rpa_type(by_id(w, "pass"), cis_password(), secret = TRUE)
      click(by_id(w, "login-btn"))
      cis_until(ctx, function() {
        m <- tryCatch(rpa_window(cis_titles[[ctx$app]], pid = ctx$pid), error = function(e) NULL)
        if (!is.null(m) && on_screen(m)) ctx$main <- m
        !is.null(ctx$main) && proc_shown(ctx)
      }, timeout = 40, label = "home view after splash")
    },

    search = function(ctx, proc_no) {
      cis_step(ctx, "search", function() {
        rpa_type(proc_input(ctx), proc_no)
        click(button(ctx, "Search"))
      }, function() {
        ctx$not_found || shown(ctx, name = proc_no, control_type = "DataItem", exact = TRUE)
      })
      !ctx$not_found
    },

    open = function(ctx) {
      cis_step(ctx, "open", function() {
        click(rpa_find(doc(ctx), name = ctx$proc, control_type = "DataItem", exact = TRUE))
        open <- by_id(doc(ctx), "open-btn")
        rpa_wait_until_enabled(open, timeout = 3)
        click(open)
      }, function() shown(ctx, name = "Summary", control_type = "TabItem", exact = TRUE))
    },

    tab = function(ctx, t) {
      cis_step(ctx, paste("tab", t), function() {
        click(rpa_wait_find(doc(ctx), name = t, control_type = "TabItem", exact = TRUE, timeout = 5))
      }, function() shown(ctx, name = tab_marker[[t]], exact = TRUE), timeout = 4)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        click(button(ctx, "Export PDF"))
      }, function() !is.null(tryCatch(rpa_window("Save report as", class_name = "#32770", pid = ctx$pid),
                                      error = function(e) NULL)), timeout = 8)
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        click(button(ctx, "⌂ Home"))
      }, function() proc_shown(ctx))
    }
  )
}
