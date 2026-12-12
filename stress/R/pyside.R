# CardioSys PySide6: Qt for Python, three builds over one data layer (stress/pyside/cis_data.py).
#   - Qt Widgets (cardiosys_qtwidgets.py): the same UIA tree as the Qt C++ build, so qt_adapter()
#     drives it. The "pyside-nonames" variant clears every objectName, which leaves AutomationIds
#     made only of class names (QApplication.QMainWindow.QStackedWidget.QWidget.QLineEdit):
#     qt_adapter(ids = FALSE) finds controls by name and, for the icon-only Home button, by place.
#   - Qt Quick (cardiosys_qml.py): one QML scene, with the widgets from either Qt Quick Controls
#     or bare Rectangle + MouseArea items (--bare), each with or without Accessible.* (--no-a11y)
#     and objectName (--no-names), under an ApplicationWindow or a plain Window (--window-root).
#     pyside_qml_adapter() below drives the variants UIA can see; pyside_qml_ocr_adapter() the
#     bare one without Accessible, which UIA cannot see at all.
#   - Qt WebEngine (cardiosys_qtweb.py): the Electron page in a QWebEngineView. Over CDP (the
#     app sets QTWEBENGINE_REMOTE_DEBUGGING from --cdp-port) electron_adapter() drives it
#     unchanged; without CDP, webview2_uia_adapter(host = "qt") drives the Chromium tree that Qt
#     bridges into UIA.
#
# What Qt Quick looks like through UIA:
#   - AutomationIds are objectName chains, as in Widgets, but an item without an objectName adds
#     its QML type ("KHomeButton_QMLTYPE_19"), whose number changes with load order: match the
#     type name, never the number.
#   - Controls are named from their text, so buttons and tabs are found by name even with no
#     Accessible.name. A TextField has no name of its own; the one Edit on the home page is the
#     procedure box.
#   - Result cells are ListItems (ItemDelegate) in Controls and DataItems (Accessible.Cell) in
#     the bare kit. The popup menu is a Menu of MenuItems; the message box is a Window with the
#     message in a Text whose objectName is modalText.
#   - Bare items are in the tree only through Accessible.*: a Text without Accessible.role is not
#     there at all, which is why the bare kit's labels carry Accessible.role: StaticText.
#   - Qt Quick's FileDialog is the Windows shell dialog (#32770), so the shared Save As code works.

pyside_qml_adapter <- function(named = TRUE, cell = c("ListItem", "DataItem")) {
  cell <- match.arg(cell)
  by_id <- function(m, id, ...) rpa_find(m, automation_id = paste0("\\.", id, "$"), regex = TRUE, ...)
  # In the bare kit the objectName is on the field's Rectangle, which is not in the tree; its
  # TextInput child is, as an Edit with a class-name id. Either way it is the page's only Edit.
  proc_edit <- function(m) {
    if (named) { e <- try_find(m, automation_id = "\\.procEdit$", regex = TRUE, control_type = "Edit"); if (!is.null(e)) return(e) }
    rpa_find(m, control_type = "Edit")
  }
  # Controls Menus and Dialogs scale in: wait until the control stops moving, or the click lands beside it.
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
    if (named) return(by_id(m, "homeButton", control_type = "Button"))
    rpa_find(m, automation_id = "\\.KHomeButton_QMLTYPE_[0-9]+$", regex = TRUE, control_type = "Button")
  }
  button <- function(m, name) rpa_wait_find(m, name = name, control_type = "Button", exact = TRUE, timeout = 5)
  click <- function(el) rpa_click(el, method = "mouse")
  shown <- function(...) on_screen(try_find(...))

  modal_text <- function(m) {
    e <- try_find(m, automation_id = "\\.modalText$", regex = TRUE)
    if (!is.null(e) && on_screen(e)) e else NULL
  }
  answer_inpage <- function(ctx) {
    m <- ctx$main
    if (is.null(m)) return(FALSE)
    msg <- modal_text(m)
    if (is.null(msg)) return(FALSE)
    text <- info(msg)$name
    # The box's own buttons: Controls' Dialog puts them under KDialog, the bare kit under "modal".
    btns <- rpa_find_all(m, automation_id = "(KDialog|\\.modal)\\.[A-Za-z]*Button_QMLTYPE_[0-9]+$",
                         regex = TRUE, control_type = "Button")
    names <- vapply(btns, function(b) info(b)$name, character(1))
    if (!length(names)) return(FALSE)   # still opening; next poll
    ans <- cis_choose(ctx, text, names)
    # The Controls Dialog scales in like the Menu does: click once the button holds still.
    click(settled(btns[[match(ans, names)]]))
    # The app has one message box. A Yes can reopen it at once with the next message (the
    # session warning after "Record not filled"), in the same frame, so it may never be seen
    # closed: done means closed or showing another text. If neither, the click missed while
    # the box was moving; the next poll answers it again.
    done <- tryCatch(rpa_wait_for(function() {
      e <- modal_text(m)
      is.null(e) || !identical(tryCatch(info(e)$name, error = function(err) ""), text)
    }, timeout = 3, interval = 0.05, label = "in-scene message box to close"), error = function(e) FALSE)
    if (!isFALSE(done)) cis_note_dialog(ctx, "in-scene", text, ans)
    TRUE
  }

  # One label that only the chosen tab shows.
  tab_marker <- c(Summary = "Date of birth", Procedure = "Cardiologist", Haemodynamics = "Cardiac output (L/min)",
                  Medications = "Medication")

  list(
    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      cis_login_native(ctx)
    },

    search = function(ctx, proc_no) {
      m <- ctx$main
      cis_step(ctx, "search", function() {
        rpa_type(rpa_wait_find_fn(function() proc_edit(m)), proc_no)
        click(button(m, "Search"))
      }, function() ctx$not_found || shown(m, name = proc_no, control_type = cell, exact = TRUE))
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "open", function() {
        click(rpa_find(m, name = ctx$proc, control_type = cell, exact = TRUE))
        click(rpa_wait_until_enabled(button(m, "Open"), timeout = 5))
      }, function() shown(m, name = "Summary", control_type = "TabItem", exact = TRUE))
    },

    tab = function(ctx, t) {
      m <- ctx$main
      cis_step(ctx, paste("tab", t), function() {
        click(rpa_wait_find(m, name = t, control_type = "TabItem", exact = TRUE, timeout = 5))
      }, function() {
        if (t == "Reports") return(shown(m, control_type = "List"))
        shown(m, name = tab_marker[[t]], control_type = "Text", exact = TRUE)
      }, timeout = 4)
    },

    export = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "export", function() {
        click(button(m, "Actions"))
        click(settled(rpa_wait_find(m, name = "Export PDF...", control_type = "MenuItem", exact = TRUE, timeout = 5)))
      }, function() !is.null(save_as_window(ctx$pid)), timeout = 8)
    },

    home = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "home", function() {
        click(home_button(m))
      }, function() shown(m, control_type = "Edit") &&
        is.null(try_find(m, name = "Summary", control_type = "TabItem", exact = TRUE)))
    }
  )
}

# The Edit can take a moment to enter the tree after the page switches.
rpa_wait_find_fn <- function(f, timeout = 5) {
  rpa_wait_for(function() tryCatch(f(), error = function(e) NULL), timeout = timeout, interval = 0.05,
               label = "element in the UIA tree")
}

# Bare Qt Quick with no Accessible.*: UIA shows the window, its title bar and one empty group.
# Like Dear PyGui, it is driven from what is on screen: text is found and read with OCR, inputs
# are clicked by their label plus the layout's offset (scaled by the window's DPI) and read
# back with Ctrl+A, Ctrl+C, and the icon-only Home button is found from the File menu above it.
# Save As is still the native shell dialog, so the shared UIA Save As code handles it.
pyside_qml_ocr_adapter <- function(root) {
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")
  prompts <- c("No procedure found", "Record not filled", "Unsigned report", "Session will expire",
               "Wrong user ID")
  yes_no <- "Record not filled|Unsigned report"

  win <- function(ctx) if (!is.null(ctx$main)) ctx$main else ctx$signin
  px <- function(ctx, n) round(n * ctx$scale)
  screen <- function(ctx, max_age = 0.3) {
    if (!is.null(ctx$ocr_t) && secs(ctx$ocr_t) < max_age) return(ctx$ocr)
    t0 <- Sys.time()
    ctx$ocr <- rpa_ocr(win(ctx), scale = 2)
    ctx$ocr_t <- Sys.time()
    ctx$ocr_ms <- c(ctx$ocr_ms, 1000 * secs(t0))
    ctx$ocr
  }
  forget <- function(ctx) ctx$ocr_t <- NULL
  find <- function(ctx, text, regex = FALSE, max_age = 0.3)
    rpa_find_text(text, regex = regex, all = TRUE, words = screen(ctx, max_age))
  seen <- function(ctx, text, regex = FALSE) nrow(find(ctx, text, regex)) > 0L
  # Matches come sorted top to bottom; the first is the top-most.
  wait_word <- function(ctx, text, regex = FALSE, timeout = 5) {
    m <- NULL
    rpa_wait_for(function() {
      m <<- find(ctx, text, regex, max_age = 0)
      if (nrow(m)) TRUE else NULL
    }, timeout = timeout, interval = 0.05, label = sprintf("'%s' on screen", text))
    m
  }
  click_at <- function(x, y) {
    rpa_mouse_move(x, y)
    Sys.sleep(0.04)
    rpa_mouse_click(x, y)
  }
  click_word <- function(ctx, text, regex = FALSE, timeout = 5) {
    m <- wait_word(ctx, text, regex, timeout)[1L, ]
    click_at(m$center_x, m$center_y)
    forget(ctx)
    invisible(m)
  }
  fill <- function(ctx, x, y, text, secret = FALSE) {
    click_at(x, y)
    Sys.sleep(0.05)
    rpa_key_chord(c("ctrl", "a"))
    rpa_type(win(ctx), text, mode = "unicode", secret = secret)
    forget(ctx)
    if (secret) return(invisible(TRUE))
    got <- rpa_with_clipboard({
      rpa_clipboard_set("")
      rpa_key_chord(c("ctrl", "a"))
      rpa_key_chord(c("ctrl", "c"))
      tryCatch(rpa_wait_for(function() { v <- rpa_clipboard_get(); if (nzchar(v)) v else NULL },
                            timeout = 2, interval = 0.05, label = "copied text"),
               error = function(e) "")
    })
    rpa_key_chord("end")
    if (!identical(got, text)) stop(sprintf("typed '%s' but the field reads back '%s'", text, got), call. = FALSE)
    invisible(TRUE)
  }

  answer_inpage <- function(ctx) {
    w <- screen(ctx, max_age = 0)
    m <- NULL
    for (p in prompts) {
      m <- rpa_find_text(p, words = w)
      if (nrow(m)) break
    }
    if (!nrow(m)) return(FALSE)
    # The message is one line in a box centred over the dimmed page, which OCR still reads:
    # keep only the words of that line that start inside the box.
    line <- w[w$line == m$line & w$x >= m$x - 4 & w$x < m$x + px(ctx, 560), , drop = FALSE]
    text <- paste(line$text[order(line$x)], collapse = " ")
    buttons <- if (grepl(yes_no, text, ignore.case = TRUE)) c("Yes", "No") else "OK"
    ans <- cis_choose(ctx, text, buttons)
    # OCR reads "OK" as "0K" now and then.
    btn <- rpa_find_text(if (ans == "OK") "^[O0]K$" else sprintf("^%s$", ans), regex = TRUE, all = TRUE, words = w)
    btn <- btn[btn$y > m$y + px(ctx, 10) & btn$y < m$y + px(ctx, 130) &
                 btn$center_x > m$x - px(ctx, 30) & btn$center_x < m$x + px(ctx, 620), , drop = FALSE]
    if (!nrow(btn)) return(FALSE)   # still drawing; next poll
    click_at(btn$center_x[1], btn$center_y[1])
    cis_note_dialog(ctx, "in-scene", text, ans)
    forget(ctx)
    tryCatch(rpa_wait_for(function() {
      g <- rpa_find_text(m$text, words = screen(ctx, max_age = 0))
      if (!nrow(g) || abs(g$y[1] - m$y) > 4 || abs(g$x[1] - m$x) > 4) TRUE else NULL
    }, timeout = 3, interval = 0.05, label = "message box to close"), error = function(e) NULL)
    TRUE
  }

  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]

  list(
    access_path = "ocr+keys",

    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      w <- rpa_wait_window(cis_signin, timeout = 30)
      ctx$signin <- w
      i <- info(w)
      ctx$pid <- i$pid
      # The scene is 1000 logical pixels wide; the frame adds about 16 at 100 %.
      ctx$scale <- max(1, round(4 * (i$right - i$left) / 1016) / 4)
      cis_check_sandbox(ctx$pid)
      cis_close_explorer(ctx)
      rpa_window_focus(w)
      # Each box sits under its label: label line, 8 px spacing, then a 32 px box.
      u <- wait_word(ctx, "User ID", timeout = 15)[1L, ]
      fill(ctx, u$x + px(ctx, 40), u$y + u$height + px(ctx, 28), "cardio1")
      p <- wait_word(ctx, "Password")[1L, ]
      fill(ctx, p$x + px(ctx, 40), p$y + p$height + px(ctx, 28), cis_password(), secret = TRUE)
      click_word(ctx, "Log in")
      cis_until(ctx, function() {
        m <- tryCatch(rpa_window(cis_titles[[ctx$app]], pid = ctx$pid), error = function(e) NULL)
        if (!is.null(m)) ctx$main <- m
        !is.null(ctx$main) && seen(ctx, "Procedure search")
      }, timeout = 40, label = "home page after splash")
    },

    search = function(ctx, proc_no) {
      cis_step(ctx, "search", function() {
        # The label, not the results header of the same text below it.
        lab <- wait_word(ctx, "Procedure no.")[1L, ]
        fill(ctx, lab$x + lab$width + px(ctx, 60), lab$center_y, proc_no)
        rpa_key_chord("enter")
        forget(ctx)
      }, function() ctx$not_found || seen(ctx, "1 procedure found"))
      !ctx$not_found
    },

    open = function(ctx) {
      cis_step(ctx, "open", function() {
        # The procedure number is in the search box too; the result cell is the lower one.
        m <- wait_word(ctx, ctx$proc)
        cellm <- m[nrow(m), ]
        click_at(cellm$x + px(ctx, 10), cellm$center_y)
        Sys.sleep(0.1)
        click_word(ctx, "^Open$", regex = TRUE)
      }, function() seen(ctx, "Haemodynamics") && !seen(ctx, "Procedure search"))
    },

    tab = function(ctx, t) {
      proof <- c(Procedure = "Cardiologist", Haemodynamics = "Cardiac output",
                 Medications = "Medication(?!s)", Reports = "Consent form")[[t]]
      cis_step(ctx, paste("tab", t), function() {
        click_word(ctx, t)   # top-most match: the tab strip
      }, function() seen(ctx, proof, regex = t == "Medications"), timeout = 6)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        click_word(ctx, "Actions")
        wait_word(ctx, "Sign report")   # the menu is drawn
        # Top-most "Export PDF": the menu, above the page's own hint that mentions it.
        click_word(ctx, "Export PDF")
      }, function() !is.null(save_as_window(ctx$pid)), timeout = 8)
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        # Home is a drawn house icon under the File menu: same left edge, one 36 px row down.
        f <- wait_word(ctx, "^File$", regex = TRUE)[1L, ]
        click_at(f$x + px(ctx, 6), f$center_y + px(ctx, 36))
        rpa_mouse_move(f$x + px(ctx, 400), f$center_y + px(ctx, 36))
        forget(ctx)
      }, function() seen(ctx, "Procedure search") && !seen(ctx, "Haemodynamics"))
    },

    verify = function(ctx, step) {
      labels <- switch(step,
        open = c("Patient", "MRN", "Date of birth", "Sex", "Report"),
        `tab Procedure` = c("Procedure", "Date", "Cardiologist", "Access site"),
        `tab Haemodynamics` = c("LVEF", "Aortic pressure", "LVEDP", "Cardiac output"),
        `tab Medications` = "Medication",
        `tab Reports` = c("Documents", "Consent form"),
        NULL)
      ocr_verify(ctx, step, record(ctx), labels, seen, screen, forget)
    }
  )
}
