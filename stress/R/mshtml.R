# CardioSys MSHTML: the Electron page rewritten for Internet Explorer 11's engine (ES5 only), in
# two hosts that still run on Windows 11 with no browser installed:
#   - "mshtml": a .NET Framework 4.8 WinForms window around the WebBrowser control. The host
#     gives the page window.external (login, data, the event log) and its own message box and
#     SaveFileDialog, like most line-of-business apps built on that control.
#   - "hta": the same page as an HTML Application run by mshta.exe. There is no host program,
#     so hta.js does the host's work over ActiveX, and "Save report as" is an in-page dialog with
#     a path box (an HTA has no file dialog of its own); replacing a file asks with confirm().
# What UIA sees (stress/mshtml/README in the report):
#   - The page sits in an "Internet Explorer_Server" pane. DOM ids are AutomationIds, so the
#     fixed ids (#user, #proc-input, #open-btn) are selectors; record buttons get fresh ids on
#     each open and are found by name.
#   - Result cells are DataItems named by their text; role="tab" buttons are TabItems.
#   - Hidden elements ([hidden] is display: none) drop out of the tree.
#   - alert() and confirm() are #32770 boxes ("Message from webpage" in the WebBrowser host)
#     with a Static text and OK / Cancel; the runner answers them like any native box, and
#     maps a No to Cancel (cis_choose).

mshtml_adapter <- function(hta = FALSE) {
  doc <- function(ctx) {
    if (is.null(ctx$doc)) {
      ctx$doc <- rpa_wait_find(ctx$main, class_name = "Internet Explorer_Server", timeout = 10)
    }
    ctx$doc
  }
  shown <- function(ctx, ...) {
    el <- try_find(doc(ctx), ...)
    !is.null(el) && on_screen(el)
  }
  click <- function(el) rpa_click(el, method = "mouse")
  button <- function(ctx, name) rpa_wait_find(doc(ctx), name = name, control_type = "Button", exact = TRUE, timeout = 5)

  # The in-page modal (<div id="modal" role="dialog">) for "Unsigned report". The HTA's in-page
  # Save dialog is a different element (#save-dialog) and is left to save_as().
  answer_inpage <- function(ctx) {
    if (is.null(ctx$main)) return(FALSE)
    box <- try_find(doc(ctx), automation_id = "modal")
    if (is.null(box) || !on_screen(box)) return(FALSE)
    tx <- try_find(box, automation_id = "modal-text")
    text <- if (!is.null(tx) && nzchar(info(tx)$name)) info(tx)$name else info(box)$name
    text <- trimws(sub("^CardioSys\\s+", "", text))  # the box name starts with its title bar
    btns <- rpa_find_all(box, control_type = "Button")
    names <- vapply(btns, function(b) info(b)$name, character(1))
    ans <- cis_choose(ctx, text, names)
    click(btns[[match(ans, names)]])
    cis_note_dialog(ctx, "in-page", text, ans)
    rpa_wait_for(function() !shown(ctx, automation_id = "modal"), timeout = 5, label = "in-page modal to close")
    TRUE
  }

  tab_marker <- c(Summary = "Date of birth", Procedure = "Contrast volume", Haemodynamics = "Cardiac output",
                  Medications = "Allergy status", Reports = "Export PDF")

  ad <- list(
    login = function(ctx) {
      w <- rpa_wait_window(cis_signin, timeout = 40)
      ctx$pid <- info(w)$pid
      cis_check_sandbox(ctx$pid)
      cis_close_explorer(ctx)
      ctx$main <- w
      ctx$answer_inpage <- answer_inpage
      user <- rpa_wait_find(doc(ctx), automation_id = "user", timeout = 20)
      rpa_type(user, "cardio1")
      rpa_type(rpa_find(doc(ctx), automation_id = "pass"), cis_password(), secret = TRUE)
      click(rpa_find(doc(ctx), automation_id = "login-btn"))
      # Same window, new title once the splash is done.
      cis_until(ctx, function() {
        m <- tryCatch(rpa_window(cis_titles[[ctx$app]], pid = ctx$pid), error = function(e) NULL)
        !is.null(m) && shown(ctx, automation_id = "proc-input")
      }, timeout = 40, label = "home view after splash")
    },

    search = function(ctx, proc_no) {
      cis_step(ctx, "search", function() {
        rpa_type(rpa_find(doc(ctx), automation_id = "proc-input"), proc_no)
        click(rpa_find(doc(ctx), automation_id = "search-btn"))
      }, function() {
        ctx$not_found || shown(ctx, name = proc_no, control_type = "DataItem", exact = TRUE)
      })
      !ctx$not_found
    },

    open = function(ctx) {
      cis_step(ctx, "open", function() {
        click(rpa_find(doc(ctx), name = ctx$proc, control_type = "DataItem", exact = TRUE))
        open <- rpa_find(doc(ctx), automation_id = "open-btn")
        rpa_wait_until_enabled(open, timeout = 3)
        click(open)
      }, function() shown(ctx, name = "Summary", control_type = "TabItem", exact = TRUE) &&
        shown(ctx, name = ctx$proc, control_type = "Text", exact = TRUE))
    },

    tab = function(ctx, t) {
      cis_step(ctx, paste("tab", t), function() {
        click(rpa_wait_find(doc(ctx), name = t, control_type = "TabItem", exact = TRUE, timeout = 5))
      }, function() shown(ctx, name = tab_marker[[t]], exact = TRUE), timeout = 4)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        click(button(ctx, "Export PDF"))
      }, if (hta) function() shown(ctx, automation_id = "save-path") else
        function() !is.null(tryCatch(rpa_window("Save report as", class_name = "#32770", pid = ctx$pid),
                                     error = function(e) NULL)), timeout = 8)
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        click(button(ctx, "⌂ Home"))
      }, function() shown(ctx, automation_id = "proc-input"))
    }
  )

  if (hta) {
    # The HTA's own "Save report as": a path box and a Save button in the page. A file that is
    # already there is replaced after confirm(), which cis_until answers as a native box.
    ad$save_as <- function(ctx, path) {
      box <- NULL
      cis_until(ctx, function() {
        box <<- try_find(doc(ctx), automation_id = "save-path")
        !is.null(box) && on_screen(box)
      }, timeout = 15, label = "in-page Save dialog")
      started <- Sys.time()
      rpa_type(box, normalizePath(path, winslash = "\\", mustWork = FALSE))
      click(rpa_find(doc(ctx), automation_id = "save-ok"))
      cis_until(ctx, function() {
        file.exists(path) && file.mtime(path) >= started - 1 && !shown(ctx, automation_id = "save-path")
      }, timeout = 15, label = "PDF on disk")
    }
  }
  ad
}
