# CardioSys Tkinter (Tk 8.6 and Tk 9.0) and CustomTkinter.
#
# Tk has no UI Automation provider (MSAA arrives in Tk 9.1). What UIA sees of a Tk window:
#   - the TkTopLevel window, its native menu bar (an HMENU: File / Actions MenuItems that UIA can
#     click), and one unnamed "TkChild" Pane per widget, each with a real HWND and its bounds.
#     No names, no roles, no values: a Treeview, a Notebook and an Entry all look alike.
#   - tkinter.messagebox and tkinter.filedialog are the system's own dialogs (#32770 and the
#     shell's Save As), so the shared native code answers them.
# So this adapter finds things by what OCR reads on the window, and acts on the widget's HWND:
#   - an entry is the TkChild under the point right of (or below) its label; it is clicked to
#     give it Tk's focus, then the text is posted as WM_CHAR (PostMessage). Tk routes keyboard
#     input to its focus widget whatever HWND received it, so the click is not optional: posted
#     text lands in whichever entry last had focus. A posted CR does not fire <Return>, and a
#     posted button click does not press a ttk.Button (Tk tracks the real pointer), so Enter and
#     clicks are real input. What was typed is read back with Ctrl+A, Ctrl+C.
#   - Home is an icon-only ttk.Button: the left-most small TkChild on the tool bar row.
#   - after each step the record's values are read back by OCR (ad$verify), as for Dear PyGui.
#
# CustomTkinter (ctk = TRUE) draws every widget on a Tk canvas: the same TkChild panes, but no
# native menu and no message boxes. It is driven like Dear PyGui, by OCR, keys and an image:
#   - entries are found by their grey placeholder text ("User ID", "CP-YYYY-NNNN") or the label
#     beside them, clicked and typed into with unicode keystrokes;
#   - warnings are CTkToplevel windows titled "CardioSys", opened anywhere over the main window:
#     read by OCR, answered by clicking the button word ("OK" often reads "0K");
#   - Home is an icon-only CTkButton found by image template (tk/home_icon.png, which the app
#     writes); Export is a drawn "Export PDF..." button on the Reports tab;
#   - Save As is still the shell's dialog, handled by the shared code.

tk_adapter <- function(root, ctk = FALSE) {
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")
  icon <- file.path(root, "tk", "home_icon.png")
  prompts <- c("No procedure found", "Record not filled", "Unsigned report",
               "Session will expire", "Wrong user ID", "Could not write")
  yes_no <- "Record not filled|Unsigned report"

  win <- function(ctx) if (!is.null(ctx$main)) ctx$main else ctx$signin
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
  # A warning can come up over the word (a CTk popup is placed anywhere over the window), so
  # each poll answers what is open first.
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
  click_word <- function(ctx, text, regex = FALSE, pick = 1L, timeout = 5) {
    m <- wait_word(ctx, text, regex, timeout)
    m <- m[if (identical(pick, "last")) nrow(m) else pick, ]
    click_at(m$center_x, m$center_y)
    forget(ctx)
    invisible(m)
  }

  # ---- Tk widgets by HWND
  panes <- function(w) {
    els <- rpa_find_all(w, class_name = "TkChild")
    ii <- lapply(els, info)
    list(els = els, df = data.frame(left = vapply(ii, `[[`, 0, "left"), top = vapply(ii, `[[`, 0, "top"),
                                    right = vapply(ii, `[[`, 0, "right"), bottom = vapply(ii, `[[`, 0, "bottom")))
  }
  # The smallest widget under a point: the entry, not the frame around it.
  pane_at <- function(w, x, y) {
    p <- panes(w)
    d <- p$df
    k <- which(d$left <= x & d$right > x & d$top <= y & d$bottom > y)
    if (!length(k)) stop(sprintf("no Tk widget at %d,%d", as.integer(x), as.integer(y)), call. = FALSE)
    p$els[[k[which.min((d$right - d$left)[k] * (d$bottom - d$top)[k])]]]
  }
  centre <- function(e) { i <- info(e); c((i$left + i$right) %/% 2, (i$top + i$bottom) %/% 2) }

  # What the focused field holds, by Ctrl+A, Ctrl+C. A masked Tk entry copies its bullets, so
  # for a password only the length is compared (and never printed).
  read_back <- function(text, secret = FALSE) {
    got <- rpa_with_clipboard({
      rpa_clipboard_set("")
      rpa_key_chord(c("ctrl", "a"))
      rpa_key_chord(c("ctrl", "c"))
      tryCatch(rpa_wait_for(function() { v <- rpa_clipboard_get(); if (nzchar(v)) v else NULL },
                            timeout = 2, interval = 0.05, label = "copied text"),
               error = function(e) "")
    })
    rpa_key_chord("end")
    if (secret) {
      if (nchar(got) != nchar(text)) stop(sprintf("typed %d secret characters but the field holds %d", nchar(text), nchar(got)), call. = FALSE)
    } else if (!identical(got, text)) stop(sprintf("typed '%s' but the field reads back '%s'", text, got), call. = FALSE)
  }
  # Tk: focus the entry with a click, clear it, post the text to its HWND. Posted messages are
  # taken from the queue before hardware input, so the click and the Ctrl+A/Delete must be
  # processed first, or the posted text lands in the old focus widget or is then deleted:
  # wait for the input to settle, and fill once more if the field does not read back right.
  fill_pane <- function(ctx, e, text, secret = FALSE) {
    xy <- centre(e)
    for (try in 1:2) {
      click_at(xy[1], xy[2])
      Sys.sleep(0.1)
      rpa_key_chord(c("ctrl", "a"))
      rpa_key_chord("delete")
      Sys.sleep(0.15)
      rpa_post_text(e, text, secret = secret)
      Sys.sleep(0.1)
      forget(ctx)
      ok <- tryCatch({ read_back(text, secret); TRUE }, error = function(err) if (try == 2) stop(err) else FALSE)
      if (ok) break
    }
    invisible(TRUE)
  }
  # CustomTkinter: click the drawn entry, type with unicode keystrokes, and fill once more if the
  # field does not read back right (a masked CTkEntry copies nothing, so a secret is not read).
  fill_xy <- function(ctx, x, y, text, secret = FALSE) {
    for (try in 1:2) {
      click_at(x, y)
      Sys.sleep(0.05)
      rpa_key_chord(c("ctrl", "a"))
      rpa_type(win(ctx), text, mode = "unicode", secret = secret)
      forget(ctx)
      if (secret) break
      ok <- tryCatch({ read_back(text); TRUE }, error = function(err) {
        if (try == 2) stop(err)
        message("    refill: ", conditionMessage(err))
        FALSE
      })
      if (ok) break
    }
    invisible(TRUE)
  }

  # ---- CustomTkinter popups: separate CTkToplevel windows captioned "CardioSys".
  popup <- function(ctx) {
    w <- tryCatch(rpa_windows(), error = function(e) NULL)
    if (is.null(w) || !any(w$name == "CardioSys" & w$pid == ctx$pid)) return(NULL)
    tryCatch(rpa_window("^CardioSys$", regex = TRUE, pid = ctx$pid), error = function(e) NULL)
  }
  # The drawn buttons, by their panes: the bottom row of small TkChild panes, left to right,
  # leaving out the row's own frame (the pane that contains the others).
  pane_buttons <- function(p) {
    d <- panes(p)$df
    i <- info(p)
    d <- d[d$top > (i$top + i$bottom) / 2 & d$bottom - d$top < 45, , drop = FALSE]
    d <- unique(d)
    outer <- vapply(seq_len(nrow(d)), function(k) any(d$left[-k] >= d$left[k] & d$right[-k] <= d$right[k] &
                                                       (d$left[-k] > d$left[k] | d$right[-k] < d$right[k])), logical(1))
    d <- d[!outer, , drop = FALSE]
    d[order(d$left), , drop = FALSE]
  }
  answer_inpage <- function(ctx) {
    p <- popup(ctx)
    if (is.null(p)) return(FALSE)
    # A CTkToplevel can end up behind the main window (a known CustomTkinter quirk). OCR of its
    # rectangle then reads the main window, and its grab still blocks every click there.
    tryCatch(rpa_window_focus(p), error = function(e) NULL)
    o <- tryCatch(rpa_ocr(p, scale = 2), error = function(e) NULL)
    if (is.null(o) || !nrow(o)) return(FALSE)
    lines <- attr(o, "lines")
    # The prompt can follow a stray glyph: at the top of the window OCR read "E Session will
    # expire in 5 minutes.", so look for it anywhere in the line and drop what comes before.
    pos <- vapply(lines, function(l) {
      r <- vapply(prompts, function(pr) regexpr(pr, l, fixed = TRUE)[[1]], 0L)
      if (any(r > 0L)) min(r[r > 0L]) else 0L
    }, 0L)
    at <- which(pos > 0L)
    if (!length(at)) return(FALSE)   # still drawing; next poll
    lines[at[1]] <- substring(lines[at[1]], pos[at[1]])
    btn_line <- grep("^(Yes|No|[O0]K)( No)?$", lines)
    btn_line <- btn_line[btn_line > at[1]]
    end <- if (length(btn_line)) btn_line[1] - 1L else length(lines)
    text <- paste(lines[at[1]:end], collapse = " ")
    buttons <- if (grepl(yes_no, text)) c("Yes", "No") else "OK"
    find_btn <- function(words, ans) if (ans == "OK") rpa_find_text("(?<!\\S)[O0]K(?!\\S)", regex = TRUE, words = words)
                                     else rpa_find_text(ans, words = words)
    # White words on the blue drawn buttons: in the whole popup OCR often drops "Yes No" (it
    # reads "OK"). Read the button strip on its own, larger, before choosing.
    if (!nrow(find_btn(o, buttons[1]))) {
      i <- info(p)
      strip <- c(i$left, i$top + (i$bottom - i$top) * 0.55, i$right - i$left, (i$bottom - i$top) * 0.45)
      o2 <- tryCatch(rpa_ocr(round(strip), scale = 3), error = function(e) NULL)
      if (!is.null(o2) && nrow(find_btn(o2, buttons[1]))) o <- o2
    }
    ans <- cis_choose(ctx, text, buttons)
    b <- find_btn(o, ans)
    if (nrow(b)) {
      xy <- c(b$center_x[1], b$center_y[1])
    } else {
      # OCR did not read the button: take it by place, if the row has one pane per button.
      d <- tryCatch(pane_buttons(p), error = function(e) NULL)
      if (is.null(d) || nrow(d) != length(buttons)) return(FALSE)
      k <- match(ans, buttons)
      xy <- c((d$left[k] + d$right[k]) %/% 2, (d$top[k] + d$bottom[k]) %/% 2)
      message(sprintf("    popup: '%s' by its pane (OCR read: %s)", ans, paste(attr(o, "lines"), collapse = " | ")))
    }
    click_at(xy[1], xy[2])
    cis_note_dialog(ctx, "ctk-popup", text, ans)
    forget(ctx)
    tryCatch(rpa_wait_for(function() if (is.null(popup(ctx))) TRUE else NULL,
                          timeout = 3, interval = 0.05, label = "popup to close"), error = function(e) NULL)
    TRUE
  }

  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]
  # The "Procedure no." label, not the results table's column heading below it.
  proc_label <- function(ctx) {
    m <- wait_word(ctx, "Procedure no.")
    m[which.min(m$y), ]
  }
  # The window's OCR also reads a message box that is over it, and Tk's "No procedure found"
  # box contains "procedure found": the status line is "1 procedure found. Select it, ...".
  found <- function(ctx) if (ctk) seen(ctx, "Found at row") else
    seen(ctx, "procedure found") && !seen(ctx, "No procedure")
  proof <- c(Procedure = "Cardiologist", Haemodynamics = "Cardiac output",
             Medications = "Medication(?!s)", Reports = "Documents")

  list(
    access_path = if (ctk) "ocr+image+keys" else "hwnd+postmessage+ocr",

    login = function(ctx) {
      if (ctk) ctx$answer_inpage <- answer_inpage
      w <- rpa_wait_window(cis_signin, timeout = 30)
      ctx$signin <- w
      ctx$pid <- info(w)$pid
      cis_check_sandbox(ctx$pid)
      cis_close_explorer(ctx)
      rpa_window_focus(w)
      if (ctk) {
        # OCR reads the grey "Password" placeholder but not "User ID" (too faint on the dark
        # field). The User ID entry is placed from the layout: between the subtitle line and
        # the Password entry, at 46% of that gap (pady 14+6 above it, 28 px tall, 6+6 between).
        p <- wait_word(ctx, "Password", timeout = 15)[1L, ]
        s <- wait_word(ctx, "Cardiology")[1L, ]
        sub_bottom <- s$y + s$height
        fill_xy(ctx, p$center_x, round(sub_bottom + 0.46 * (p$center_y - sub_bottom)), "cardio1")
        fill_xy(ctx, p$center_x, p$center_y, cis_password(), secret = TRUE)
      } else {
        # The entries sit under their labels.
        u <- wait_word(ctx, "User ID", timeout = 15)[1L, ]
        fill_pane(ctx, pane_at(w, u$x + 40, u$y + u$height + 16), "cardio1")
        p <- wait_word(ctx, "Password")[1L, ]
        fill_pane(ctx, pane_at(w, p$x + 40, p$y + p$height + 16), cis_password(), secret = TRUE)
      }
      rpa_key_chord("enter")
      cis_until(ctx, function() {
        m <- tryCatch(rpa_window(cis_titles[[ctx$app]], pid = ctx$pid), error = function(e) NULL)
        if (!is.null(m) && on_screen(m)) ctx$main <- m
        !is.null(ctx$main) && seen(ctx, "Procedure search")
      }, timeout = 40, label = "main window after splash")
    },

    search = function(ctx, proc_no) {
      cis_step(ctx, "search", function() {
        lab <- proc_label(ctx)
        # The entry sits to the right of its label.
        if (ctk) fill_xy(ctx, lab$x + lab$width + 60L, lab$center_y, proc_no)
        else fill_pane(ctx, pane_at(ctx$main, lab$x + lab$width + 40L, lab$center_y), proc_no)
        rpa_key_chord("enter")
        forget(ctx)
      }, function() ctx$not_found || found(ctx))
      !ctx$not_found
    },

    open = function(ctx) {
      cis_step(ctx, "open", function() {
        # The lowest match is the results row (the hint line and the entry hold it too).
        click_word(ctx, ctx$proc, pick = "last")
        Sys.sleep(0.15)
        click_word(ctx, "^Open$", regex = TRUE)
      }, function() seen(ctx, "Haemodynamics") && !seen(ctx, "Procedure search"))
    },

    tab = function(ctx, t) {
      cis_step(ctx, paste("tab", t), function() {
        click_word(ctx, t)   # top-most match: the tab bar
      }, function() seen(ctx, proof[[t]], regex = TRUE), timeout = 6)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        if (ctk) {
          click_word(ctx, "Export")   # OCR often reads "PDF" as "POF"
        } else {
          # Tk's menu bar is a native HMENU, so UIA finds and clicks "Actions". But Tk draws the
          # menu's items itself (owner-drawn): UIA lists them with no names, only command ids.
          # So the popup (#32768) is read by OCR and the item's words are clicked.
          rpa_click(rpa_find(ctx$main, name = "Actions", control_type = "MenuItem", exact = TRUE), method = "mouse")
          m <- NULL
          rpa_wait_for(function() {
            pop <- tryCatch(rpa_window(class_name = "#32768", pid = ctx$pid), error = function(e) NULL)
            # The menu fades in, and OCR often reads "PDF" as "POF": match the first word.
            m <<- rpa_find_text("Export", words = rpa_ocr(pop, scale = 2))
            if (nrow(m)) TRUE else NULL
          }, timeout = 5, interval = 0.1, label = "'Export PDF...' in the Actions menu")
          click_at(m$center_x[1], m$center_y[1])
        }
      }, function() !is.null(save_as_window(ctx$pid)), timeout = 8)
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        if (ctk) {
          m <- rpa_wait_image(icon, region = ctx$main, timeout = 5)
          click_at(m$center_x, m$center_y)
        } else {
          # The icon-only Home button: the left-most small widget on the tool bar row.
          top <- info(ctx$main)$top
          p <- panes(ctx$main)
          d <- p$df
          k <- which(d$right - d$left < 48 & d$bottom - d$top < 48 & d$top < top + 110)
          if (!length(k)) stop("no tool bar button found", call. = FALSE)
          xy <- centre(p$els[[k[which.min(d$left[k])]]])
          click_at(xy[1], xy[2])
        }
        rpa_mouse_move(info(ctx$main)$left + 500, info(ctx$main)$top + 300)
        forget(ctx)
      }, function() seen(ctx, "Procedure search") && !seen(ctx, "Haemodynamics"))
    },

    # F-pass: what OCR reads must be the record the robot asked for.
    verify = function(ctx, step) {
      labels <- switch(step,
        open = c("Patient", "MRN", "Date of birth", "Sex", "Report"),
        `tab Procedure` = c("Procedure", "Date", "Cardiologist", "Access site"),
        `tab Haemodynamics` = c("LVEF", "Aortic pressure", "LVEDP", "Cardiac output"),
        `tab Medications` = "Medication",
        `tab Reports` = c("Documents", if (ctk) "Export"),
        NULL)
      ocr_verify(ctx, step, record(ctx), labels, seen, screen, forget)
    }
  )
}
