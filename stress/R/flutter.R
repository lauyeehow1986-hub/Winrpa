# CardioSys Flutter (stress/flutter): one FLUTTERVIEW child window that Flutter draws into, with
# its semantics tree bridged into UI Automation. Two builds of the same exe:
#   - "flutter":       Semantics(identifier:) on the leaf controls and tooltips on the icon-only
#                      toolbar buttons (Home, Refresh, Print).
#   - "flutter-noids": --no-ids, so no identifiers and no tooltips: Home has no name at all.
#
# What Flutter 3.47 looks like through UIA (probed, not taken from the docs):
#   - The tree is served by the engine's own UIA provider and is there as soon as the window
#     is: no empty first walk, no wake-up needed. Buttons carry Invoke; the Edits take a value.
#   - Semantics(identifier:) never reaches UIA: every AutomationId is empty in both builds, so
#     everything is found by name, type and place.
#   - Roles are coarse. Tabs are Text named "Haemodynamics\nTab 3 of 5" with no pattern at all;
#     the File/Actions menu buttons and the DataTable cells are Text too. These are clicked with
#     the mouse. Popup menu entries and dialog buttons are Buttons with Invoke.
#   - Dialogs (showDialog) are drawn in the canvas: no window of their own. The modal barrier
#     takes the page below out of the tree while one is up, so a known prompt Text plus
#     Yes/No/OK Buttons is the dialog.
#   - Save As is the Windows shell dialog, opened by the C++ runner over a method channel, so
#     the shared Save As code handles it.
#   - The CustomPaint ECG strip has no semantics: it is not in the tree at all.

flutter_adapter <- function(ids = TRUE) {
  click <- function(el) rpa_click(el, method = "mouse")
  shown <- function(...) on_screen(try_find(...))
  tab_el <- function(m, t) try_find(m, name = paste0("^", t, "\n"), regex = TRUE, control_type = "Text")
  edit <- function(m) rpa_find(m, control_type = "Edit")
  button <- function(m, name) rpa_wait_find(m, name = name, control_type = "Button", exact = TRUE, timeout = 5)
  # Popup menus and dialogs scale in: wait until the control stops moving before a mouse click.
  settled <- function(el) {
    last <- NULL
    rpa_wait_for(function() {
      r <- unlist(info(el)[c("left", "top", "right", "bottom")])
      same <- !is.null(last) && identical(r, last)
      last <<- r
      if (same && on_screen(el)) TRUE else NULL
    }, timeout = 3, interval = 0.06, label = "control to hold still")
    el
  }
  home_button <- function(m) {
    if (ids) return(button(m, "Home"))
    # No tooltip, no name: the leftmost unnamed Button, the first of the toolbar's icons.
    b <- Filter(function(e) { i <- info(e); !nzchar(i$name) && on_screen(e) }, rpa_find_all(m, control_type = "Button"))
    if (!length(b)) stop("no unnamed toolbar button found", call. = FALSE)
    b[[which.min(vapply(b, function(e) info(e)$left, numeric(1)))]]
  }

  dialog_buttons <- c("Yes", "No", "OK")
  in_canvas_dialog <- function(m) {
    btns <- Filter(on_screen, rpa_find_all(m, control_type = "Button"))
    names <- vapply(btns, function(b) info(b)$name, character(1))
    keep <- names %in% dialog_buttons
    if (!any(keep)) return(NULL)
    texts <- Filter(function(n) cis_known_prompt(n),
                    vapply(rpa_find_all(m, control_type = "Text"), function(e) info(e)$name, character(1)))
    if (!length(texts)) return(NULL)
    list(text = texts[[1]], buttons = btns[keep], names = names[keep])
  }
  answer_inpage <- function(ctx) {
    m <- ctx$main
    if (is.null(m)) return(FALSE)
    d <- tryCatch(in_canvas_dialog(m), error = function(e) NULL)
    if (is.null(d)) return(FALSE)
    ans <- cis_choose(ctx, d$text, d$names)
    # Invoke, not the mouse: the dialog may still be scaling in.
    rpa_click(d$buttons[[match(ans, d$names)]])
    # A Yes can open the next dialog in the same frame (the session warning after "Record not
    # filled"): done means gone or showing another text.
    done <- tryCatch(rpa_wait_for(function() {
      n <- tryCatch(in_canvas_dialog(m), error = function(e) NULL)
      is.null(n) || !identical(n$text, d$text)
    }, timeout = 3, interval = 0.05, label = "in-canvas dialog to close"), error = function(e) FALSE)
    if (!isFALSE(done)) cis_note_dialog(ctx, "in-canvas", d$text, ans)
    TRUE
  }

  tab_marker <- c(Summary = "Date of birth", Procedure = "Cardiologist", Haemodynamics = "Cardiac output (L/min)",
                  Medications = "Medication", Reports = "Documents")

  list(
    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      # Wake-up: time from the first UIA query on the sign-in window to its Edits being there.
      w <- rpa_wait_window(cis_signin, timeout = 30)
      t0 <- Sys.time()
      rpa_wait_for(function() length(rpa_find_all(w, control_type = "Edit")) >= 2, timeout = 10,
                   interval = 0.01, label = "sign-in fields in the tree")
      ctx$wake <- c(ctx$wake, secs(t0))
      cis_login_native(ctx)
    },

    search = function(ctx, proc_no) {
      m <- ctx$main
      cis_step(ctx, "search", function() {
        rpa_type(rpa_wait_find_fn(function() edit(m)), proc_no)
        rpa_click(button(m, "Search"))
      }, function() ctx$not_found || shown(m, name = proc_no, control_type = "Text", exact = TRUE))
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "open", function() {
        # The cell is Text with no pattern; a mouse click selects its DataRow.
        click(rpa_find(m, name = ctx$proc, control_type = "Text", exact = TRUE))
        rpa_click(rpa_wait_until_enabled(button(m, "Open"), timeout = 5))
      }, function() on_screen(tab_el(m, "Summary")))
    },

    tab = function(ctx, t) {
      m <- ctx$main
      cis_step(ctx, paste("tab", t), function() {
        el <- rpa_wait_find_fn(function() { e <- tab_el(m, t); if (is.null(e)) stop("no tab") else e })
        click(el)
      }, function() shown(m, name = tab_marker[[t]], control_type = "Text", exact = TRUE), timeout = 4)
    },

    export = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "export", function() {
        click(rpa_find(m, name = "Actions", control_type = "Text", exact = TRUE))
        rpa_click(settled(button(m, "Export PDF...")))
      }, function() !is.null(save_as_window(ctx$pid)), timeout = 8)
    },

    home = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "home", function() {
        rpa_click(home_button(m))
      }, function() shown(m, control_type = "Edit") && is.null(tab_el(m, "Summary")))
    },

    report = function(ctx) {
      if (length(ctx$wake)) {
        cat(sprintf("  UIA wake-up: sign-in fields in the tree %.0f ms after the first query (%s)\n",
                    1000 * max(ctx$wake), if (ids) "flutter" else "flutter-noids"))
      }
    }
  )
}
