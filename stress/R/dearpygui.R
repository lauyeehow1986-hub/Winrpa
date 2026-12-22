# CardioSys Dear PyGui. Dear PyGui (Dear ImGui on the GPU) draws everything inside one GLFW
# window: UI Automation sees a single pane with no children, so there is nothing to find by
# selector. This adapter works the way a person does, from what is on the screen:
#   - Text is found and read with winrpa's OCR (rpa_ocr / rpa_find_text, Windows' own engine).
#     One OCR read of the window per poll is shared by the dialog check and the step check
#     (rpa_find_text(words = ...)), so polling stays cheap.
#   - Inputs are clicked by their hint text or by their label plus an offset, then typed into
#     with unicode keystrokes; what was typed is read back with Ctrl+A, Ctrl+C.
#   - Warnings are drawn popups at random positions: recognised by their text, answered by
#     clicking the button word found under it.
#   - Home is an icon-only image button: found by image template (dearpygui/home_icon.png, which
#     the app writes; only icon pixels, so it matches in the dark and light themes).
#   - After each step, values on screen are checked against data/procedures.csv (ad$verify),
#     since there is no UIA readback to trust instead.
# The same adapter drives the Kivy build (app = "kivy"): Kivy draws with OpenGL in one SDL2
# window and has no accessibility layer either. Only the icon template's folder, where the Save
# dialog's input sits under its label, and scan-code key chords differ.

dpg_adapter <- function(root, app = c("dearpygui", "kivy")) {
  app <- match.arg(app)
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")
  icon <- file.path(root, app, "home_icon.png")
  # Pixels from the bottom of the "File name" label to the middle of the input under it.
  save_dy <- c(dearpygui = 16L, kivy = 34L)[[app]]
  # SDL2 (Kivy) reads the hardware scan code of a key event and ignores Ctrl chords sent as bare
  # virtual keys; GLFW (Dear PyGui) takes either, so it keeps the virtual keys it was tested with.
  key <- function(keys) rpa_key_chord(keys, use_scancode = app == "kivy")
  # Kivy's popup wraps "<file> already exists. Replace it?" between the two words, so there it
  # is found by "already" alone.
  exists_word <- if (app == "kivy") "already" else "already exists"
  # Windows OCR read "expire" as "expre" on this window at 175% display scale, so the session
  # warning is found by its first two words.
  prompts <- c("No procedure found", "Record not filled", "Unsigned report",
               "Session will", "Invalid user name", exists_word)
  yes_no <- "Record not filled|Unsigned report|already exists"

  win <- function(ctx) if (!is.null(ctx$main)) ctx$main else ctx$signin
  # OCR at scale 2. When Windows stretches this window (display scale above 100%), winrpa reads
  # the window's own unscaled rendering instead of the screen (attr "source" is "window"). On 348
  # such captures of Dear PyGui's Haemodynamics tab at 125/150/175%, all from checks that had
  # failed, scale 2 read every field except the LVEF value, which it dropped; scale 1.25 with linear
  # resizing read the LVEF value in all 348 but lost other fields. So ocr_verify asks for that
  # second reading (ctx$ocr_second) only for a value the first one missed.
  read_window <- function(ctx) {
    if (!isTRUE(ctx$ocr_second)) return(rpa_ocr(win(ctx), scale = 2))
    old <- options(winrpa.ocr_interp = 1L)
    on.exit(options(old))
    rpa_ocr(win(ctx), scale = 1.25)
  }
  # One OCR read of the window, reused for max_age seconds.
  screen <- function(ctx, max_age = 0.3) {
    if (!is.null(ctx$ocr_t) && secs(ctx$ocr_t) < max_age) return(ctx$ocr)
    t0 <- Sys.time()
    ctx$ocr <- read_window(ctx)
    ctx$ocr_t <- Sys.time()
    ctx$ocr_ms <- c(ctx$ocr_ms, 1000 * secs(t0))
    ctx$ocr
  }
  forget <- function(ctx) ctx$ocr_t <- NULL
  find <- function(ctx, text, regex = FALSE, max_age = 0.3)
    rpa_find_text(text, regex = regex, all = TRUE, words = screen(ctx, max_age))
  seen <- function(ctx, text, regex = FALSE) nrow(find(ctx, text, regex)) > 0L
  wait_word <- function(ctx, text, regex = FALSE, timeout = 5) {
    m <- NULL
    rpa_wait_for(function() {
      m <<- find(ctx, text, regex, max_age = 0)
      if (nrow(m)) TRUE else NULL
    }, timeout = timeout, interval = 0.05, label = sprintf("'%s' on screen", text))
    m
  }
  # Dear ImGui acts on a click only if the mouse was over the item on an earlier frame,
  # so hover first.
  click_at <- function(x, y) {
    rpa_mouse_move(x, y)
    Sys.sleep(0.06)
    rpa_mouse_click(x, y)
  }
  # Windows OCR read the button as "Export POF..." on this window at 175% display scale.
  export_rx <- "Export P[DO0]F"
  click_word <- function(ctx, text, regex = FALSE, dx = 0, dy = 0, timeout = 5) {
    m <- wait_word(ctx, text, regex, timeout)[1L, ]
    click_at(m$center_x + dx, m$center_y + dy)
    forget(ctx)
    invisible(m)
  }

  # Click into an input, replace its text, and (unless secret) read it back.
  fill <- function(ctx, x, y, text, secret = FALSE) {
    click_at(x, y)
    Sys.sleep(0.05)
    key(c("ctrl", "a"))
    rpa_type(win(ctx), text, mode = "unicode", secret = secret)
    forget(ctx)
    if (secret) return(invisible(TRUE))
    got <- rpa_with_clipboard({
      # A few copies leave the clipboard empty (0 to 8 in 9 rounds of Dear PyGui, at 100%
      # display scale as well as above it); the one with a screenshot shows the text in the
      # field. The cause is not known. An empty copy is asked for again (and counted); a copy
      # of the wrong text is not.
      v <- ""
      for (i in 1:3) {
        rpa_clipboard_set("")
        key(c("ctrl", "a"))
        key(c("ctrl", "c"))
        v <- tryCatch(rpa_wait_for(function() { v <- rpa_clipboard_get(); if (nzchar(v)) v else NULL },
                                   timeout = 2, interval = 0.05, label = "copied text"),
                      error = function(e) "")
        if (nzchar(v)) break
        ctx$empty_copies <- c(ctx$empty_copies, text)
      }
      v
    })
    key("end")
    if (!identical(got, text)) {
      stop(sprintf("typed '%s' but the field reads back '%s'", text, got), call. = FALSE)
    }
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
    # The prompt may wrap onto a second line; join the lines that start in the same column.
    # The popup opens anywhere over the page, so keep only words inside its columns: the
    # prompt starts the popup's text, except "already exists", which follows a file name.
    from <- if (p == exists_word) m$x - 380 else m$x - 4
    to <- m$x + 380
    if (app == "kivy" && p == exists_word) {
      # A Kivy popup can open beside page text on the same row ("Report status", a document
      # name), which the 380 px reach would take in. The popup's text starts at the leftmost
      # word joined to "already" on its line (gaps under 40 px).
      row <- w[w$line == m$line[1] & w$x <= m$x, , drop = FALSE]
      row <- row[order(row$x, decreasing = TRUE), , drop = FALSE]
      from <- m$x
      for (i in seq_len(nrow(row))[-1]) {
        if (from - (row$x[i] + row$width[i]) > 40) break
        from <- row$x[i]
      }
      from <- from - 4
      to <- from + 380
    }
    # At most one wrapped line (about 22 px down); the buttons and the page below come later.
    lines <- w[w$y >= m$y - 2 & w$y < m$y + 30 & w$x >= from & w$x < to, , drop = FALSE]
    text <- ocr_rows_text(lines)
    buttons <- if (grepl(yes_no, text, ignore.case = TRUE)) c("Yes", "No") else "OK"
    ans <- cis_choose(ctx, text, buttons)
    # OCR reads the drawn "OK" as "0K" as often as not.
    btn <- rpa_find_text(if (ans == "OK") "^[O0]K$" else sprintf("^%s$", ans), regex = TRUE, all = TRUE, words = w)
    # The match can sit mid-line ("... already exists"), and OCR may drop the words before it
    # (a long file name), so the buttons can start well left of anything read on that line.
    on_line <- w$line == m$line[1] & w$x >= m$x - 380
    right <- max(w$x[on_line] + w$width[on_line])
    btn <- btn[btn$y > m$y & btn$y < m$y + 140 & btn$center_x > m$x - 380 & btn$center_x < right + 40, , drop = FALSE]
    btn <- btn[order(btn$x), , drop = FALSE]
    if (!nrow(btn)) {
      # Windows OCR drops low-contrast button text (white on Kivy's grey buttons) whenever
      # brighter text shares the image, even in a band under the prompt. A strip holding only
      # the button row reads it, so read 50-px strips below the prompt's last line, inside the
      # popup's columns, until the button shows up.
      r <- rpa_element_info(win(ctx))
      x0 <- max(min(lines$x) - 20, r$left)
      wd <- min(420, r$right - x0)
      y1 <- max(lines$y + lines$height) + 2
      pat <- if (ans == "OK") "^[O0]K$" else sprintf("^%s$", ans)
      for (dy in seq(0, 100, by = 25)) {
        if (y1 + dy + 50 > r$bottom) break
        b <- tryCatch(rpa_ocr(as.integer(c(x0, y1 + dy, wd, 50)), scale = 2), error = function(e) w[0, ])
        btn <- rpa_find_text(pat, regex = TRUE, all = TRUE, words = b)
        if (nrow(btn)) break
      }
      btn <- btn[order(btn$x), , drop = FALSE]
    }
    if (!nrow(btn)) return(FALSE)  # popup still drawing; next poll
    click_at(btn$center_x[1], btn$center_y[1])
    cis_note_dialog(ctx, "in-page", text, ans)
    forget(ctx)
    tryCatch(rpa_wait_for(function() {
      g <- rpa_find_text(m$text, words = screen(ctx, max_age = 0))
      if (!nrow(g) || abs(g$y[1] - m$y) > 4 || abs(g$x[1] - m$x) > 4) TRUE else NULL
    }, timeout = 3, interval = 0.05, label = "popup to close"), error = function(e) NULL)
    TRUE
  }

  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]

  list(
    access_path = "ocr+image+keys",

    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      # F-pass: each failed attempt leaves a screenshot and what OCR read beside it. The UIA dump
      # rpa_step writes holds only the title bar here.
      ctx$on_fail <- function(ctx, label) cis_evidence(ctx, label, screen(ctx, max_age = 0))
      w <- rpa_wait_window(cis_signin, timeout = 30)
      ctx$signin <- w
      ctx$pid <- info(w)$pid
      cis_check_sandbox(ctx$pid)
      cis_close_explorer(ctx)
      rpa_window_focus(w)
      u <- wait_word(ctx, "User name", timeout = 15)[1L, ]
      fill(ctx, u$center_x, u$center_y, "cardio1")
      p <- wait_word(ctx, "Password")[1L, ]
      fill(ctx, p$center_x, p$center_y, cis_password(), secret = TRUE)
      click_word(ctx, "Log in")
      cis_until(ctx, function() {
        m <- tryCatch(rpa_window(cis_titles[[ctx$app]], pid = ctx$pid), error = function(e) NULL)
        if (!is.null(m)) ctx$main <- m
        !is.null(ctx$main) && seen(ctx, "Procedure search")
      }, timeout = 40, label = "main window after splash")
      if (cis_fit_to_screen(ctx$main)) {
        forget(ctx)
        wait_word(ctx, "Procedure search", timeout = 10)
      }
    },

    search = function(ctx, proc_no) {
      cis_step(ctx, "search", function() {
        lab <- wait_word(ctx, "Procedure no.")[1L, ]
        # The input sits to the right of its label.
        fill(ctx, lab$x + lab$width + 60L, lab$center_y, proc_no)
        key("enter")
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
                 Medications = "Medication 1", Reports = export_rx)[[t]]
      cis_step(ctx, paste("tab", t), function() {
        click_word(ctx, t)   # top-most match: the tab bar
      }, function() seen(ctx, proof, regex = t == "Reports"), timeout = 6)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        click_word(ctx, export_rx, regex = TRUE)
      }, function() seen(ctx, "Save report as") && seen(ctx, "File name"), timeout = 8)
    },

    save_as = function(ctx, path) {
      cis_until(ctx, function() seen(ctx, "File name"), timeout = 15, label = "Save As dialog")
      started <- Sys.time()
      lab <- find(ctx, "File name", max_age = 0)[1L, ]
      # The file-name input is the row under the label.
      fill(ctx, lab$x + 150L, lab$y + lab$height + save_dy, normalizePath(path, winslash = "\\", mustWork = FALSE))
      key("enter")
      forget(ctx)
      cis_until(ctx, function() {
        file.exists(path) && file.mtime(path) >= started - 1 && !seen(ctx, "File name")
      }, timeout = 15, label = "PDF on disk")
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        # A row that failed at the Save dialog leaves it open, and it blocks the Home button.
        if (seen(ctx, "Save report as")) click_word(ctx, "Cancel")
        m <- rpa_wait_image(icon, region = win(ctx), timeout = 5)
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
      ocr_verify(ctx, step, record(ctx), labels, seen, screen, forget)
    }
  )
}

# The words' text in reading order: top to bottom by row, then left to right. OCR numbers its
# lines in its own order and may split one row into two "lines" whose tops differ by a pixel
# ("No procedure found for CP-" and "2026-9999."), so rows are found from the words' vertical
# centres: a new row starts where the centre drops by more than half a word height.
ocr_rows_text <- function(words) {
  if (!nrow(words)) return("")
  words <- words[order(words$center_y), , drop = FALSE]
  row <- cumsum(c(TRUE, diff(words$center_y) > stats::median(words$height) / 2))
  paste(words$text[order(row, words$x)], collapse = " ")
}

# F-pass read-back shared by the OCR adapters (Dear PyGui, bare Qt Quick). After a step, the
# record's values must be on screen as OCR reads it, and the view's labels are counted for the
# label-accuracy figure. `seen`, `screen` and `forget` are the adapter's own OCR helpers.
ocr_verify <- function(ctx, step, r, labels, seen, screen, forget) {
  if (!nrow(r)) return(invisible(TRUE))
  want <- switch(step,
    open = r$patient_name,
    `tab Haemodynamics` = c(r$lvef, r$cardiac_output),
    `tab Medications` = sub(" .*", "", strsplit(r$medications, ";")[[1]][1]),
    NULL)
  # Label accuracy: of the labels this view draws, how many does one fresh OCR read find?
  if (length(labels)) {
    forget(ctx)
    hit <- vapply(labels, function(x) seen(ctx, x), logical(1))
    words <- lengths(strsplit(labels, " "))
    ctx$label_words <- c(ctx$label_words, sum(words))
    ctx$label_hits <- c(ctx$label_hits, sum(words[hit]))
    if (!all(hit)) ctx$label_miss <- c(ctx$label_miss, labels[!hit])
  }
  if (is.null(want)) return(invisible(TRUE))
  # Windows OCR reads "47 %" as "4796" (the % as 96, the space lost): a number may carry
  # that tail, and nothing else.
  shown <- function(x) {
    if (!grepl("^[0-9.]+$", x)) {
      if (seen(ctx, x)) return(TRUE)
      # Windows OCR reads a capital I as l ("Lina lyer"): let I, l and 1 stand for each other.
      rx <- gsub("[Il1]", "[Il1]", gsub("([^[:alnum:] ])", "\\\\\\1", x, perl = TRUE))
      return(seen(ctx, sprintf("(?<!\\S)%s(?!\\S)", rx), regex = TRUE))
    }
    # Regex runs on the whole OCR line, so bound the word with lookarounds, not ^ and $.
    seen(ctx, sprintf("(?<!\\S)%s(%%|96)?(?!\\S)", gsub(".", "\\.", x, fixed = TRUE)), regex = TRUE)
  }
  forget(ctx)
  miss <- want[!vapply(want, shown, logical(1))]
  if (length(miss)) {
    Sys.sleep(0.3); forget(ctx)   # a frame late? read once more
    miss <- miss[!vapply(miss, shown, logical(1))]
  }
  if (length(miss) && identical(attr(ctx$ocr, "source"), "window")) {
    # A value the first OCR setting dropped may be read at the second (see read_window).
    ctx$ocr_second <- TRUE; forget(ctx)
    found <- vapply(miss, shown, logical(1))
    ctx$ocr_second <- NULL; forget(ctx)
    ctx$second_reads <- c(ctx$second_reads, miss[found])
    miss <- miss[!found]
  }
  if (length(miss)) {
    ev <- cis_evidence(ctx, paste("verify", step), screen(ctx, max_age = 0))
    stop(sprintf("%s: expected '%s' on screen for %s, not read by OCR (see %s)",
                 step, paste(miss, collapse = "', '"), ctx$proc, basename(ev[["dump"]])), call. = FALSE)
  }
  invisible(TRUE)
}
