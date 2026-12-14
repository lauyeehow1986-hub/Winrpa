# CardioSys drawn on one HTML <canvas>, in the existing Electron build (stress/electron, started
# with --canvas; the page is stress/electron/canvas/).
#
# The page has a DOM, but the DOM holds nothing: one <canvas> and a <script>, no text, no
# controls and no accessibility tree. Every view, field, table, tab and in-app warning is pixels.
# That is what a remote-desktop or Citrix session gives a robot, but here the pixels are local
# and lossless, so what goes wrong is down to "DOM present, content absent" and not to the
# transport (compression, scaling, latency).
#
# So this adapter uses CDP once, at sign-in, to prove the page has loaded and holds no content
# (a <canvas>, 0 characters of text), then closes the CDP session. From then on it works like the
# CustomTkinter adapter, by OCR, mouse clicks and unicode SendInput:
#   - fields are found from the label beside or above them, clicked, and typed into with unicode
#     keystrokes (the canvas takes keypress events). What was typed is read back twice: with
#     Ctrl+A, Ctrl+C (the page copies the field, as an <input> would; never the password) and by
#     OCR of the field on its own, larger;
#   - white labels on the blue buttons (Log in, Search, Export PDF, OK, Yes) are often missed by
#     OCR of the whole window, so the button's strip is read on its own at scale 3;
#   - the in-canvas warnings ("No procedure found", "Record not filled", "Unsigned report") are
#     read by OCR of the box and answered by clicking the button word; the session warning and
#     Save As are native and go to the shared code;
#   - after each step what OCR reads must be the record the robot asked for (ad$verify), and a
#     failed attempt leaves a screenshot and the OCR read beside it (ctx$on_fail).

canvas_adapter <- function(root, port = 9236L) {
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")
  prompts <- c("No procedure found", "Record not filled", "Unsigned report", "Procedure data not found")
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
  read_region <- function(ctx, region, scale = 3) {
    t0 <- Sys.time()
    o <- rpa_ocr(round(region), scale = scale)
    ctx$ocr_ms <- c(ctx$ocr_ms, 1000 * secs(t0))
    o
  }
  find <- function(ctx, text, regex = FALSE, max_age = 0.3)
    rpa_find_text(text, regex = regex, all = TRUE, words = screen(ctx, max_age))
  seen <- function(ctx, text, regex = FALSE) nrow(find(ctx, text, regex)) > 0L
  # A warning can come up over the word, so each poll answers what is open first.
  wait_word <- function(ctx, text, regex = FALSE, timeout = 5) {
    m <- NULL
    rpa_wait_for(function() {
      if (!is.null(ctx$pid) && !is.na(ctx$pid)) cis_answer_all(ctx)
      m <<- find(ctx, text, regex, max_age = 0)
      if (nrow(m)) TRUE else NULL
    }, timeout = timeout, interval = 0.05, label = sprintf("'%s' on screen", text))
    m
  }
  top_most <- function(m) m[which.min(m$y), , drop = FALSE]
  click_at <- function(x, y) {
    rpa_mouse_move(x, y)
    Sys.sleep(0.05)
    rpa_mouse_click(x, y)
  }
  click_word <- function(ctx, text, regex = FALSE) {
    m <- top_most(wait_word(ctx, text, regex))
    click_at(m$center_x, m$center_y)
    forget(ctx)
    invisible(m)
  }
  # A blue button: read its strip on its own, larger, and click the word.
  click_blue <- function(ctx, word, region) {
    b <- rpa_find_text(word, words = read_region(ctx, region))
    if (!nrow(b)) stop(sprintf("OCR did not read the '%s' button", word), call. = FALSE)
    click_at(b$center_x[1], b$center_y[1])
    forget(ctx)
    invisible(b)
  }

  # OCR confuses O/0 and I/l/1/| and drops spaces: compare on a folded form. The caret drawn after
  # the last character may read as one more "1".
  fold <- function(x) gsub("[IL|!]", "1", gsub("O", "0", toupper(gsub("\\s+", "", x))))
  shows <- function(read, want) {
    r <- fold(read); w <- fold(want)
    any(r == w | r == paste0(w, "1"))
  }
  # What the focused field holds, by Ctrl+A, Ctrl+C.
  copy_back <- function() {
    got <- rpa_with_clipboard({
      rpa_clipboard_set("")
      rpa_key_chord(c("ctrl", "a"))
      rpa_key_chord(c("ctrl", "c"))
      tryCatch(rpa_wait_for(function() { v <- rpa_clipboard_get(); if (nzchar(v)) v else NULL },
                            timeout = 2, interval = 0.05, label = "copied text"),
               error = function(e) "")
    })
    rpa_key_chord("end")   # drop the selection, so a retyped value replaces nothing by mistake
    got
  }
  # Click the field, select what it holds, type; then read it back by clipboard and by OCR of the
  # field's own rectangle (`box`: x, y, width, height). A secret is not read back: the page never
  # copies it, and it is drawn as bullets. Sign-in proves it.
  fill <- function(ctx, x, y, box, text, secret = FALSE) {
    for (try in 1:2) {
      click_at(x, y)
      Sys.sleep(0.05)
      rpa_key_chord(c("ctrl", "a"))
      rpa_type(win(ctx), text, mode = "unicode", secret = secret)
      forget(ctx)
      if (secret) return(invisible(TRUE))
      problem <- NULL
      got <- copy_back()
      if (!identical(got, text)) {
        problem <- sprintf("typed '%s' but the field copies '%s'", text, got)
      } else {
        lines <- attr(read_region(ctx, box), "lines")
        if (!shows(lines, text)) problem <- sprintf("typed '%s' but OCR of the field reads '%s'", text, paste(lines, collapse = " | "))
      }
      if (is.null(problem)) return(invisible(TRUE))
      if (try == 2) {
        ev <- cis_evidence(ctx, "fill", screen(ctx, max_age = 0))
        stop(sprintf("%s (see %s)", problem, basename(ev[["dump"]])), call. = FALSE)
      }
      message("    refill: ", problem)
    }
  }

  # ---- in-canvas warnings: a box drawn over the page, with the window dimmed behind it.
  answer_inpage <- function(ctx) {
    if (is.null(ctx$main) && is.null(ctx$signin)) return(FALSE)
    o <- tryCatch(screen(ctx, max_age = 0.15), error = function(e) NULL)
    if (is.null(o) || !nrow(o)) return(FALSE)
    k <- NULL
    for (pr in prompts) { k <- rpa_find_text(pr, words = o); if (nrow(k)) break }
    if (is.null(k) || !nrow(k)) return(FALSE)
    k <- k[1, ]
    # The box is opaque: read it on its own, so the dimmed page behind does not mix into the text.
    # Its text starts 24 px in from the box's left edge and about 60 px below its top; the box
    # is 480 x 200, with the buttons along the bottom. Read the inside of the box only.
    box <- c(k$x - 22, k$y - 6, 476, 144)
    b <- read_region(ctx, box, scale = 2)
    lines <- attr(b, "lines")
    at <- grep(paste(prompts, collapse = "|"), lines)
    if (!length(at)) return(FALSE)
    btn <- grep("^((Yes|No|[O0]K)\\s*)+$", lines)
    btn <- btn[btn > at[1]]
    end <- if (length(btn)) btn[1] - 1L else length(lines)
    text <- paste(lines[at[1]:end], collapse = " ")
    buttons <- if (grepl(yes_no, text)) c("Yes", "No") else "OK"
    ans <- cis_choose(ctx, text, buttons)
    find_btn <- function(words) if (ans == "OK") rpa_find_text("(?<!\\S)[O0]K(?!\\S)", regex = TRUE, words = words)
                                else rpa_find_text(sprintf("(?<!\\S)%s(?!\\S)", ans), regex = TRUE, words = words)
    hit <- find_btn(b)
    if (!nrow(hit)) hit <- find_btn(read_region(ctx, c(k$x - 22, k$y + 80, 476, 58)))   # the button row, larger
    if (!nrow(hit)) {
      message(sprintf("    in-canvas warning: '%s' button not read (%s)", ans, paste(lines, collapse = " | ")))
      return(FALSE)
    }
    click_at(hit$center_x[1], hit$center_y[1])
    cis_note_dialog(ctx, "in-canvas", text, ans)
    forget(ctx)
    tryCatch(rpa_wait_for(function() if (!seen(ctx, substr(text, 1, 16))) TRUE else NULL,
                          timeout = 3, interval = 0.05, label = "warning to close"), error = function(e) NULL)
    TRUE
  }

  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]
  # The "Procedure no." label, not the results table's column heading below it.
  proc_label <- function(ctx) top_most(wait_word(ctx, "Procedure no."))
  # A value is on screen if some OCR line, folded, contains it folded; with `with`, a line that
  # also holds that; with `below`, only words under that y.
  on_line <- function(ctx, value, with = NULL, below = -Inf) {
    o <- screen(ctx)
    o <- o[o$y > below, , drop = FALSE]
    if (!nrow(o)) return(FALSE)
    lines <- fold(vapply(split(o$text, o$line), paste, "", collapse = " "))
    hit <- grepl(fold(value), lines, fixed = TRUE)
    if (!is.null(with)) hit <- hit & grepl(fold(with), lines, fixed = TRUE)
    any(hit)
  }
  proof <- c(Procedure = "Contrast volume", Haemodynamics = "Cardiac output",
             Medications = "Allergy status", Reports = "Catheterisation report")
  dom <- NULL

  list(
    access_path = "cdp-load+ocr+sendinput",

    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      ctx$on_fail <- function(ctx, label) cis_evidence(ctx, label, screen(ctx, max_age = 0))
      w <- rpa_wait_window(cis_signin, timeout = 30)
      ctx$signin <- w
      ctx$pid <- info(w)$pid
      cis_check_sandbox(ctx$pid)
      cis_close_explorer(ctx)

      # CDP for the page load only: the page is up, and its DOM holds no content.
      web <- rpa_web_connect(port = port, timeout = 20)
      facts <- tryCatch({
        rpa_wait_for(function() {
          v <- rpa_web_eval(web, "document.readyState === 'complete' && !!document.querySelector('canvas') && document.querySelector('canvas').width > 0")
          if (isTRUE(v) || identical(v, "true")) TRUE else NULL
        }, timeout = 20, interval = 0.1, label = "canvas page loaded")
        rpa_web_eval(web, paste0(
          "JSON.stringify({elements: document.body.getElementsByTagName('*').length,",
          " tags: [...document.body.children].map(e => e.tagName).join(' '),",
          " text: document.body.innerText.trim().length,",
          " inputs: document.querySelectorAll('input, textarea, button, select, [contenteditable], [role]').length,",
          " canvas: document.querySelector('canvas').width + 'x' + document.querySelector('canvas').height})"))
      }, finally = rpa_web_close(web))
      dom <<- facts
      num <- function(key) as.integer(sub(sprintf('.*"%s":([0-9]+).*', key), "\\1", facts))
      if (!grepl('"tags":"CANVAS SCRIPT"', facts, fixed = TRUE) || num("text") != 0L || num("inputs") != 0L) {
        stop("the canvas page's DOM is not empty: ", facts, call. = FALSE)
      }
      message("  page loaded (CDP, then closed): ", facts)
      ctx$web <- NULL

      rpa_window_focus(w)
      u <- wait_word(ctx, "User ID", timeout = 15)[1L, ]
      # The fields sit under their labels: 312 x 38, 10 px below the label's baseline. OCR reads
      # the field's inside only (a border would read as "|").
      fill(ctx, u$x + 60, u$y + u$height + 28, c(u$x + 3, u$y + u$height + 13, 304, 32), "cardio1")
      p <- wait_word(ctx, "Password")[1L, ]
      fill(ctx, p$x + 60, p$y + p$height + 28, NULL, cis_password(), secret = TRUE)
      # "Log in" is a blue button under the password field.
      click_blue(ctx, "Log in", c(p$x - 10, p$y + p$height + 56, 200, 64))
      cis_until(ctx, function() {
        m <- tryCatch(rpa_window(cis_titles[[ctx$app]], pid = ctx$pid), error = function(e) NULL)
        if (!is.null(m) && on_screen(m)) ctx$main <- m
        !is.null(ctx$main) && seen(ctx, "Procedure search")
      }, timeout = 40, label = "main window after splash")
    },

    search = function(ctx, proc_no) {
      cis_step(ctx, "search", function() {
        lab <- proc_label(ctx)
        # The field is right of its label (240 x 38); Search is the blue button right of it.
        right <- lab$x + lab$width
        fill(ctx, right + 80, lab$center_y, c(right + 22, lab$center_y - 15, 234, 30), proc_no)
        click_blue(ctx, "Search", c(right + 262, lab$center_y - 26, 120, 52))
      }, function() ctx$not_found || seen(ctx, "Found 1 record"))
      !ctx$not_found
    },

    open = function(ctx) {
      cis_step(ctx, "open", function() {
        # Select the results row by its procedure number (the lowest match: whole-window OCR
        # seldom reads the typed field above it, but may), then Open. Matched folded: OCR reads "Iyer" as "lyer".
        m <- NULL
        rpa_wait_for(function() {
          o <- screen(ctx, max_age = 0)
          m <<- o[fold(o$text) == fold(ctx$proc), , drop = FALSE]
          if (nrow(m)) TRUE else NULL
        }, timeout = 5, interval = 0.05, label = sprintf("'%s' in the results row", ctx$proc))
        m <- m[which.max(m$y), ]
        click_at(m$center_x, m$center_y)
        forget(ctx)
        Sys.sleep(0.1)
        click_word(ctx, "(?<!\\S)Open(?!\\S)", regex = TRUE)
      }, function() seen(ctx, "Haemodynamics") && !seen(ctx, "Procedure search"))
    },

    tab = function(ctx, t) {
      cis_step(ctx, paste("tab", t), function() {
        click_word(ctx, t)   # top-most match: the tab bar
      }, function() seen(ctx, proof[[t]]), timeout = 6)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        # Export PDF is the blue button under the Documents table's last row.
        cf <- top_most(wait_word(ctx, "Consent form"))
        click_blue(ctx, "Export", c(cf$x - 20, cf$y + 30, 300, 70))
      }, function() !is.null(save_as_window(ctx$pid)), timeout = 8)
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        # After a failed step the home view may already be up: then there is nothing to click.
        if (!seen(ctx, "Procedure search")) click_word(ctx, "(?<!\\S)Home(?!\\S)", regex = TRUE)
      }, function() seen(ctx, "Procedure search") && !seen(ctx, "Haemodynamics"))
    },

    # F-pass: what OCR reads must be the record the robot asked for.
    verify = function(ctx, step) {
      r <- record(ctx)
      forget(ctx)
      # search: the procedure number and MRN in the results row (under the column headings, not
      # the typed field); save: "Saved CP-..._cath_report.pdf" on Reports; home: the table is empty.
      checks <- switch(step,
        search = list(list(r$proc_no, NULL, TRUE), list(r$mrn, NULL, TRUE)),
        home = list(list("Enter a procedure number", NULL, FALSE)),
        NULL)
      row_top <- function() { h <- find(ctx, "Cardiologist"); if (nrow(h)) max(h$y) + 8 else Inf }
      ok <- function(k) on_line(ctx, k[[1]], k[[2]], if (k[[3]]) row_top() else -Inf)
      want <- vapply(checks, function(k) paste(c(k[[1]], k[[2]]), collapse = " + "), "")
      # "Saved <file>" is grey and small: read its line on its own, at scale 3.
      if (step == "save") {
        sv <- find(ctx, "Saved")
        line <- if (nrow(sv)) attr(read_region(ctx, c(sv$x[1] - 6, sv$y[1] - 8, 440, sv$height[1] + 16)), "lines") else character()
        want_file <- paste0("Saved ", r$proc_no, "_cath_report.pdf")
        # "_" may read as a space or be dropped: the line must hold "Saved" and this record's number.
        if (!any(grepl("SAVED", fold(line), fixed = TRUE) & grepl(fold(r$proc_no), fold(line), fixed = TRUE))) {
          ev <- cis_evidence(ctx, "verify save", screen(ctx, max_age = 0))
          stop(sprintf("save: expected '%s' for %s, OCR read '%s' (see %s)", want_file, ctx$proc,
                       paste(line, collapse = " | "), basename(ev[["dump"]])), call. = FALSE)
        }
      }
      if (length(checks)) {
        miss <- want[!vapply(checks, ok, logical(1))]
        if (length(miss)) { Sys.sleep(0.3); forget(ctx); miss <- want[!vapply(checks, ok, logical(1))] }
        if (length(miss)) {
          ev <- cis_evidence(ctx, paste("verify", step), screen(ctx, max_age = 0))
          stop(sprintf("%s: expected '%s' on screen for %s, not read by OCR (see %s)",
                       step, paste(miss, collapse = "', '"), ctx$proc, basename(ev[["dump"]])), call. = FALSE)
        }
      }
      labels <- switch(step,
        open = c("Patient", "MRN", "Date of birth", "Sex", "Attending"),
        `tab Procedure` = c("Procedure", "Date", "Operator", "Contrast volume", "Access site", "Fluoroscopy time"),
        `tab Haemodynamics` = c("LVEF", "Aortic pressure", "LVEDP", "Cardiac output"),
        `tab Medications` = "Allergy status",
        `tab Reports` = c("Document", "Type", "Status", "Catheterisation report", "Consent form", "Export PDF"),
        NULL)
      ocr_verify(ctx, step, r, labels, seen, screen, forget)
    },

    report = function(ctx) if (!is.null(dom)) cat("  canvas DOM at load:", dom, "\n")
  )
}
