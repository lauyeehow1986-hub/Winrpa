# CardioSys GTK 3 and GTK 4 (MSYS2 UCRT64 builds, run with MSYS2's Python and PyGObject).
#
# GTK has no UI Automation provider on Windows. GTK 3's ATK has no Windows bridge, and MSYS2
# builds GTK 4 with its AccessKit backend switched off ("accesskit - Disabled during GTK build"
# in libgtk-4-1.dll). So UIA sees:
#   - GTK 3: the top-level window (class gdkWindowToplevel) and its system title bar, no more;
#   - GTK 4: the top-level window (class gdkSurfaceToplevel) and nothing inside it. GTK 4 draws
#     its own title bar, and its window rectangle takes in a drop shadow round the visible frame.
# This adapter drives both the way the Dear PyGui adapter does, from the screen:
#   - text is found and read with winrpa's OCR; inputs sit right of their labels ("User name",
#     "Password", "Procedure no."), are clicked there, typed into with unicode keystrokes and
#     read back with Ctrl+A, Ctrl+C;
#   - warnings are separate top-level windows of the app's process (GTK 3: Gtk.MessageDialog
#     captioned "CardioSys"; GTK 4: Gtk.AlertDialog, captioned "."), read by OCR and answered by
#     clicking the button word;
#   - Save As is the shell's own dialog (#32770) in both builds, so the shared native code
#     fills it (cis_save_as) and answers its replace prompt;
#   - Home is an icon-only button, found by image template (gtk/home_icon.png, which the app
#     writes);
#   - after each step the record's values are read back by OCR (ad$verify).

gtk_adapter <- function(root, ver = 3L) {
  ver <- as.integer(ver)
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")
  icon <- file.path(root, "gtk", "home_icon.png")
  toplevel <- if (ver == 4L) "gdkSurfaceToplevel" else "gdkWindowToplevel"
  prompts <- c("No procedure found", "Record not filled", "Unsigned report",
               "Session will expire", "Invalid user name", "Could not save")
  yes_no <- "Record not filled|Unsigned report"
  # Pixels from a label's left edge to a point inside the input right of it: the app gives
  # each label a 120 px column and 12 px of spacing.
  field_dx <- 132L + 60L

  win <- function(ctx) if (!is.null(ctx$main)) ctx$main else ctx$signin
  # An app that has exited (the GTK 4 app ended when its GDI objects ran out) fails
  # every later row the same way: say so with a cis_session_lost, which stops the run.
  lost_if_gone <- function(ctx, e) {
    if (inherits(e, "cis_session_lost")) stop(e)
    if (!is.null(ctx$pid) && !(ctx$pid %in% rpa_processes()$pid))
      stop(structure(class = c("cis_gtk_app_gone", "cis_session_lost", "error", "condition"),
                     list(message = sprintf("the GTK %d app (pid %d) has exited (%s)", ver, ctx$pid,
                                            conditionMessage(e)), call = NULL)))
    stop(e)
  }
  # The window's rectangle and handle; a dead window from a gone app becomes cis_session_lost.
  winfo <- function(ctx, e = win(ctx)) tryCatch(info(e), error = function(err) lost_if_gone(ctx, err))
  # The part of the window that is the app. GTK 4's rectangle includes its shadow (14 px left
  # and right, 12 above, 17 below at 100% scale), where OCR reads whatever is behind.
  area <- function(ctx) {
    r <- winfo(ctx)
    inset <- if (ver == 4L) c(14L, 12L, 14L, 17L) else c(0L, 0L, 0L, 0L)
    as.integer(c(r$left + inset[1], r$top + inset[2],
                 r$right - r$left - inset[1] - inset[3], r$bottom - r$top - inset[2] - inset[4]))
  }
  screen <- function(ctx, max_age = 0.3) {
    if (!is.null(ctx$ocr_t) && secs(ctx$ocr_t) < max_age) return(ctx$ocr)
    t0 <- Sys.time()
    ctx$ocr <- tryCatch(rpa_ocr(area(ctx), scale = 2), error = function(e) lost_if_gone(ctx, e))
    ctx$ocr_t <- Sys.time()
    ctx$ocr_ms <- c(ctx$ocr_ms, 1000 * secs(t0))
    ctx$ocr
  }
  forget <- function(ctx) ctx$ocr_t <- NULL
  find <- function(ctx, text, regex = FALSE, max_age = 0.3)
    rpa_find_text(text, regex = regex, all = TRUE, words = screen(ctx, max_age))
  seen <- function(ctx, text, regex = FALSE) nrow(find(ctx, text, regex)) > 0L
  # For readback only: Windows OCR skips some short values at scale 2 (GTK 3's "56 %" beside
  # LVEF was not read at scales 1, 2, 2.5, 3 or 4, and was read at 1.5 and 1.75). Before a value
  # counts as missing, read the same window again at those two scales; each rescue is counted.
  seen_v <- function(ctx, text, regex = FALSE) {
    if (seen(ctx, text, regex)) return(TRUE)
    if (!identical(ctx$alt_t, ctx$ocr_t)) { ctx$alt <- list(); ctx$alt_t <- ctx$ocr_t }
    for (sc in c("1.5", "1.75")) {
      if (is.null(ctx$alt[[sc]])) ctx$alt[[sc]] <- rpa_ocr(area(ctx), scale = as.numeric(sc))
      if (nrow(rpa_find_text(text, regex = regex, all = TRUE, words = ctx$alt[[sc]]))) {
        ctx$ocr_rescue <- c(ctx$ocr_rescue, sprintf("%s @%s", text, sc))
        return(TRUE)
      }
    }
    FALSE
  }
  # A warning can open over the word, so each poll answers what is open first.
  wait_word <- function(ctx, text, regex = FALSE, timeout = 5) {
    m <- NULL
    rpa_wait_for(function() {
      if (!is.null(ctx$pid)) cis_answer_all(ctx)
      m <<- find(ctx, text, regex, max_age = 0)
      if (nrow(m)) TRUE else NULL
    }, timeout = timeout, interval = 0.05, label = sprintf("'%s' on screen", text))
    m
  }
  click_at <- function(x, y) {
    rpa_mouse_move(x, y)
    Sys.sleep(0.05)
    rpa_mouse_click(x, y)
  }
  click_word <- function(ctx, text, regex = FALSE, timeout = 5) {
    m <- wait_word(ctx, text, regex, timeout)[1L, ]
    click_at(m$center_x, m$center_y)
    forget(ctx)
    invisible(m)
  }
  # The top-most match: a label, not the worklist's column heading of the same name.
  top_word <- function(ctx, text, timeout = 5) {
    m <- wait_word(ctx, text, timeout = timeout)
    m[which.min(m$y), ]
  }

  read_back <- function() {
    got <- rpa_with_clipboard({
      rpa_clipboard_set("")
      rpa_key_chord(c("ctrl", "a"))
      rpa_key_chord(c("ctrl", "c"))
      tryCatch(rpa_wait_for(function() { v <- rpa_clipboard_get(); if (nzchar(v)) v else NULL },
                            timeout = 2, interval = 0.05, label = "copied text"),
               error = function(e) "")
    })
    rpa_key_chord("end")
    got
  }
  # Click the input, replace its text, and read it back; fill once more if it reads back wrong.
  # A masked GTK entry copies nothing, so a secret is not read back (the login result checks it).
  fill <- function(ctx, x, y, text, secret = FALSE) {
    for (try in 1:2) {
      click_at(x, y)
      Sys.sleep(0.05)
      rpa_key_chord(c("ctrl", "a"))
      rpa_type(win(ctx), text, mode = "unicode", secret = secret)
      forget(ctx)
      if (secret) break
      got <- read_back()
      if (identical(got, text)) break
      msg <- sprintf("typed '%s' but the field reads back '%s'", text, got)
      if (try == 2) stop(msg, call. = FALSE)
      message("    refill: ", msg)
    }
    invisible(TRUE)
  }

  # ---- warnings: other top-level windows of the app's process
  dialog <- function(ctx) {
    w <- tryCatch(rpa_windows(), error = function(e) NULL)
    if (is.null(w)) return(NULL)
    mine <- vapply(list(ctx$main, ctx$signin), function(e) if (is.null(e)) "" else as.character(winfo(ctx, e)$hwnd), "")
    w <- w[w$pid == ctx$pid & w$class_name == toplevel & !as.character(w$hwnd) %in% mine, , drop = FALSE]
    if (!nrow(w)) return(NULL)
    w[1L, ]
  }
  answer_inpage <- function(ctx) {
    d <- dialog(ctx)
    if (is.null(d)) return(FALSE)
    # Its caption exactly ("CardioSys" would also match the main window's title as a substring).
    el <- tryCatch(rpa_window(sprintf("^%s$", gsub("([^[:alnum:] ])", "\\\\\\1", d$name, perl = TRUE)), regex = TRUE,
                              class_name = toplevel, pid = ctx$pid), error = function(e) NULL)
    if (!is.null(el)) tryCatch(rpa_window_focus(el), error = function(e) NULL)
    reg <- as.integer(c(d$left, d$top, d$right - d$left, d$bottom - d$top))
    o <- tryCatch(rpa_ocr(reg, scale = 2), error = function(e) NULL)
    if (is.null(o) || !nrow(o)) return(FALSE)
    lines <- attr(o, "lines")
    pos <- vapply(lines, function(l) {
      r <- vapply(prompts, function(pr) regexpr(pr, l, fixed = TRUE)[[1]], 0L)
      if (any(r > 0L)) min(r[r > 0L]) else 0L
    }, 0L)
    at <- which(pos > 0L)
    if (!length(at)) return(FALSE)   # still drawing; next poll
    lines[at[1]] <- substring(lines[at[1]], pos[at[1]])
    btn_line <- grep("^(Yes|No|[O0]K)( No)?$", lines)
    btn_line <- btn_line[btn_line > at[1]]
    end <- if (length(btn_line)) btn_line[1] - 1L else at[1]
    # Drop one-character lines: OCR reads the title bar's close glyph as "x" and can place it here.
    body <- lines[at[1]:end]
    text <- paste(body[nchar(trimws(body)) > 1L], collapse = " ")
    buttons <- if (grepl(yes_no, text)) c("Yes", "No") else "OK"
    # cis_choose() marks the row not found (or uses the one No) as it decides; undo that if the
    # buttons are not drawn yet, so a row cannot end before its prompt is answered. (GTK 3 runs
    # ended the not-found row that way in 4 of 9 rounds: the next row closed the prompt, and
    # the last round's stayed open.)
    before <- list(not_found = ctx$not_found, no_used = ctx$no_used, retry_now = ctx$retry_now)
    ans <- cis_choose(ctx, text, buttons)
    # OCR reads "OK" as "0K" as often as not.
    b <- if (ans == "OK") rpa_find_text("(?<!\\S)[O0]K(?!\\S)", regex = TRUE, words = o)
         else rpa_find_text(sprintf("(?<!\\S)%s(?!\\S)", ans), regex = TRUE, words = o)
    # The buttons are the dialog's bottom row.
    b <- b[order(b$y, decreasing = TRUE), , drop = FALSE]
    if (!nrow(b)) {               # buttons not drawn yet; next poll
      for (k in names(before)) ctx[[k]] <- before[[k]]
      return(FALSE)
    }
    click_at(b$center_x[1], b$center_y[1])
    cis_note_dialog(ctx, "gtk-dialog", text, ans)
    forget(ctx)
    hwnd <- d$hwnd
    tryCatch(rpa_wait_for(function() {
      n <- dialog(ctx)
      if (is.null(n) || !identical(n$hwnd, hwnd)) TRUE else NULL
    }, timeout = 3, interval = 0.05, label = "dialog to close"), error = function(e) NULL)
    TRUE
  }

  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]
  # A tab's label, on the tab bar's row (its name is also a field label on some tabs).
  tab_word <- function(ctx, t) {
    bar <- top_word(ctx, "Haemodynamics")
    m <- wait_word(ctx, sprintf("(?<!\\S)%s(?!\\S)", t), regex = TRUE)
    m[which.min(abs(m$center_y - bar$center_y)), ]
  }

  list(
    access_path = "ocr+image+keys",

    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      # F-pass: each failed attempt leaves a screenshot and what OCR read beside it. The UIA dump
      # rpa_step writes holds the title bar at most.
      # When the window cannot be read (the app has gone), the dump still says what failed.
      ctx$on_fail <- function(ctx, label)
        cis_evidence(ctx, label, tryCatch(screen(ctx, max_age = 0), error = function(e) NULL))
      w <- rpa_wait_window(cis_signin, timeout = 40)
      ctx$signin <- w
      ctx$pid <- info(w)$pid
      cis_check_sandbox(ctx$pid)
      cis_close_explorer(ctx)
      rpa_window_focus(w)
      u <- wait_word(ctx, "User name", timeout = 15)[1L, ]
      fill(ctx, u$x + field_dx, u$center_y, "cardio1")
      p <- wait_word(ctx, "Password")[1L, ]
      fill(ctx, p$x + field_dx, p$center_y, cis_password(), secret = TRUE)
      click_word(ctx, "Log in")
      cis_until(ctx, function() {
        m <- tryCatch(rpa_window(cis_titles[[ctx$app]], pid = ctx$pid), error = function(e) NULL)
        if (!is.null(m)) ctx$main <- m
        !is.null(ctx$main) && seen(ctx, "Procedure search")
      }, timeout = 40, label = "main window after splash")
    },

    search = function(ctx, proc_no) {
      cis_step(ctx, "search", function() {
        lab <- top_word(ctx, "Procedure no.")
        fill(ctx, lab$x + field_dx, lab$center_y, proc_no)
        rpa_key_chord("enter")
        forget(ctx)
      }, function() ctx$not_found || seen(ctx, "Found at row"))
      !ctx$not_found
    },

    open = function(ctx) {
      cis_step(ctx, "open", function() {
        click_word(ctx, "^Open$", regex = TRUE)
      }, function() seen(ctx, "Haemodynamics") && !seen(ctx, "Procedure search"))
    },

    tab = function(ctx, t) {
      proof <- c(Procedure = "Cardiologist", Haemodynamics = "Cardiac output",
                 Medications = "Medication 1", Reports = "Documents")[[t]]
      cis_step(ctx, paste("tab", t), function() {
        m <- tab_word(ctx, t)
        click_at(m$center_x, m$center_y)
        forget(ctx)
      }, function() seen(ctx, proof), timeout = 6)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        # OCR reads the button's "PDF" as "POF" now and then.
        click_word(ctx, "Export P[DO0]F", regex = TRUE)
      }, function() !is.null(save_as_window(ctx$pid)), timeout = 8)
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        m <- rpa_wait_image(icon, region = area(ctx), timeout = 5)
        click_at(m$center_x, m$center_y)
        # Its "Home" tooltip would cover the page title: move off the button.
        rpa_mouse_move(m$center_x + 300, m$center_y)
        forget(ctx)
      }, function() seen(ctx, "Procedure search") && !seen(ctx, "Haemodynamics"))
    },

    # F-pass: what the robot sees must be the record it asked for.
    verify = function(ctx, step) {
      labels <- switch(step,
        open = c("Patient", "MRN", "Date of birth", "Sex", "Procedure"),
        `tab Procedure` = c("Procedure", "Date", "Cardiologist", "Missing"),
        `tab Haemodynamics` = c("LVEF", "Aortic pressure", "LVEDP", "Cardiac output"),
        `tab Medications` = "Medication 1",
        `tab Reports` = c("Report status", "Documents", "Export PDF"),
        NULL)
      ocr_verify(ctx, step, record(ctx), labels, seen_v, screen, forget)
    }
  )
}
