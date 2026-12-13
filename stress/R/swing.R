# CardioSys Swing with the Java Access Bridge off (app started with --no-jab). Swing draws every
# control itself, so UI Automation sees each top-level window (SunAwtFrame / SunAwtDialog) as
# one pane with no children. What UIA *does* still give is the top-level windows: their title,
# class and process. So this adapter mixes the two:
#   - Windows come from UIA: the main frame, each JOptionPane (a SunAwtDialog captioned
#     "CardioSys") and the JFileChooser (a SunAwtDialog titled "Save report as").
#   - Everything inside a window is found by OCR (rpa_ocr / rpa_find_text) of that window only,
#     clicked by its words or by a label plus an offset, typed into with unicode keystrokes,
#     and read back with Ctrl+A, Ctrl+C.
#   - Home is an icon-only toolbar button: found by image template (swing/home_icon.png,
#     written by the app; only icon pixels).
#   - After each step, values on screen are checked against data/procedures.csv (ad$verify).

swing_adapter <- function(root) {
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")
  icon <- file.path(root, "swing", "home_icon.png")
  prompts <- c("No procedure found", "Record not filled", "Unsigned report",
               "Session will expire", "Invalid user name", "already exists")
  yes_no <- "Record not filled|Unsigned report|already exists"

  # The app's top-level windows by class and title, from UIA.
  top <- function(ctx, title, class_name = "SunAwtDialog") {
    w <- tryCatch(rpa_windows(), error = function(e) NULL)
    if (is.null(w) || is.null(ctx$pid)) return(w[0, , drop = FALSE])
    w[w$pid == ctx$pid & w$class_name == class_name & w$name == title, , drop = FALSE]
  }
  window_el <- function(ctx, title, class_name = "SunAwtDialog")
    tryCatch(rpa_window(title, class_name = class_name, pid = ctx$pid), error = function(e) NULL)
  win <- function(ctx) if (!is.null(ctx$main)) ctx$main else ctx$signin

  # One OCR read per window, reused for max_age seconds.
  screen <- function(ctx, where = win(ctx), max_age = 0.3) {
    scale <- if (is.null(ctx$ocr_scale)) 4 else ctx$ocr_scale
    key <- paste(info(where)$hwnd, scale)
    hit <- ctx$ocr_cache[[key]]
    if (!is.null(hit) && secs(hit$t) < max_age) return(hit$words)
    t0 <- Sys.time()
    # Scale 4: at 2, Windows OCR loses short words in Swing's 12 px font (MRN, GTN, Missing)
    # and reads "Medication 1" as "Medication I"; at 4 it reads every label but the Export
    # button (p95 about 0.3 s a read).
    words <- rpa_ocr(where, scale = scale)
    ctx$ocr_ms <- c(ctx$ocr_ms, 1000 * secs(t0))
    if (is.null(ctx$ocr_cache)) ctx$ocr_cache <- list()
    ctx$ocr_cache[[key]] <- list(t = Sys.time(), words = words)
    words
  }
  forget <- function(ctx) ctx$ocr_cache <- list()
  find <- function(ctx, text, regex = FALSE, where = win(ctx), max_age = 0.3)
    rpa_find_text(text, regex = regex, all = TRUE, words = screen(ctx, where, max_age))
  seen <- function(ctx, text, regex = FALSE, where = win(ctx)) nrow(find(ctx, text, regex, where)) > 0L
  wait_word <- function(ctx, text, regex = FALSE, where = win(ctx), timeout = 5) {
    m <- NULL
    rpa_wait_for(function() {
      m <<- find(ctx, text, regex, where, max_age = 0)
      if (nrow(m)) TRUE else NULL
    }, timeout = timeout, interval = 0.05, label = sprintf("'%s' on screen", text))
    m
  }
  click_word <- function(ctx, text, regex = FALSE, where = win(ctx), timeout = 5) {
    m <- wait_word(ctx, text, regex, where, timeout)[1L, ]
    rpa_mouse_click(m$center_x, m$center_y)
    forget(ctx)
    invisible(m)
  }

  # Click into a text field, replace its text, and (unless secret) read it back.
  fill <- function(ctx, x, y, text, where = win(ctx), secret = FALSE) {
    type_in <- function() {
      rpa_mouse_click(x, y)
      Sys.sleep(0.05)
      rpa_key_chord(c("ctrl", "a"))
      rpa_type(where, text, mode = "unicode", secret = secret)
      forget(ctx)
    }
    # Copy the field's text. A Java field sometimes ignores the first ctrl+c after typing
    # (the JFileChooser most of all), so the copy is tried up to three times.
    read_back <- function() {
      for (i in 1:3) {
        got <- rpa_with_clipboard({
          rpa_clipboard_set("")
          rpa_key_chord(c("ctrl", "a"))
          rpa_key_chord(c("ctrl", "c"))
          tryCatch(rpa_wait_for(function() { v <- rpa_clipboard_get(); if (nzchar(v)) v else NULL },
                                timeout = 1, interval = 0.05, label = "copied text"),
                   error = function(e) "")
        })
        if (nzchar(got)) break
        rpa_mouse_click(x, y); Sys.sleep(0.1)
      }
      rpa_key_chord("end")
      got
    }
    type_in()
    if (secret) return(invisible(TRUE))
    got <- read_back()
    if (!identical(got, text)) { type_in(); got <- read_back() }   # one retype
    if (!identical(got, text)) {
      stop(sprintf("typed '%s' but the field reads back '%s'", text, got), call. = FALSE)
    }
    invisible(TRUE)
  }

  # A row that failed inside the JFileChooser leaves it open, modal over the main window, and
  # every later step would fail behind it. Cancel it with Escape.
  close_save <- function(ctx) {
    d <- top(ctx, "Save report as")
    if (!nrow(d)) return(invisible(FALSE))
    el <- window_el(ctx, "Save report as")
    if (!is.null(el)) try(rpa_window_focus(el), silent = TRUE)
    rpa_key_chord("escape")
    tryCatch(rpa_wait_for(function() !nrow(top(ctx, "Save report as")), timeout = 3,
                          interval = 0.05, label = "Save As dialog to close"), error = function(e) NULL)
    forget(ctx)
    invisible(TRUE)
  }

  # JOptionPane: a SunAwtDialog captioned "CardioSys". Read it, answer by its button word.
  answer_inpage <- function(ctx) {
    d <- top(ctx, "CardioSys")
    if (!nrow(d)) return(FALSE)
    el <- window_el(ctx, "CardioSys")
    if (is.null(el)) return(FALSE)
    w <- tryCatch(screen(ctx, el, max_age = 0), error = function(e) NULL)
    if (is.null(w) || !nrow(w)) return(FALSE)   # still painting
    text <- paste(vapply(split(w$text, w$line), paste, "", collapse = " "), collapse = " ")
    # Until Java paints it, a capture of the dialog shows whatever is behind it. Its caption is
    # drawn by Windows, so no caption read means not painted yet.
    if (!grepl("CardioSys", text, fixed = TRUE)) return(FALSE)
    if (!any(vapply(prompts, grepl, logical(1), x = text, fixed = TRUE))) {
      if (!grepl("[A-Za-z]{3}", sub("CardioSys", "", text, fixed = TRUE))) return(FALSE)
      stop(sprintf("A dialog is still open in the app ('CardioSys': %s); it is not one of CardioSys's prompts, so it was left for a person to answer.",
                   substr(text, 1, 120)), call. = FALSE)
    }
    buttons <- if (grepl(yes_no, text)) c("Yes", "No") else "OK"
    # Pass the message from its prompt on: OCR puts the caption and the icon ("CardioSys x )")
    # first, and cis_choose matches prompts at the start ("^No procedure found"). A file name
    # comes before "already exists", so that one starts at the procedure number.
    hit <- prompts[vapply(prompts, grepl, logical(1), x = text, fixed = TRUE)][1]
    msg <- substring(text, regexpr(if (hit == "already exists") "CP-|already exists" else hit, text))
    # Whole words, not a regex: regex runs on the OCR line, and the buttons share one
    # ("Yes • No", the dot being the focus ring). Windows OCR reads OK as "0K".
    btn_of <- function(b) {
      r <- do.call(rbind, lapply(if (b == "OK") c("OK", "0K") else b,
                                 function(x) rpa_find_text(x, all = TRUE, words = w)))
      if (is.null(r) || !nrow(r)) NULL else r[which.max(r$y), , drop = FALSE]   # bottom row
    }
    found <- lapply(buttons, btn_of)
    # Buttons not painted yet: wait for the next poll before deciding anything. cis_choose
    # records the decision (not found, the one No), so it runs only when the click can follow.
    if (any(vapply(found, is.null, logical(1)))) return(FALSE)
    ans <- cis_choose(ctx, msg, buttons)
    btn <- found[[match(ans, buttons)]]
    rpa_mouse_click(btn$center_x, btn$center_y)
    cis_note_dialog(ctx, "joptionpane", msg, ans)
    forget(ctx)
    hwnd <- d$hwnd[1]
    tryCatch(rpa_wait_for(function() !hwnd %in% top(ctx, "CardioSys")$hwnd,
                          timeout = 3, interval = 0.05, label = "dialog to close"), error = function(e) NULL)
    TRUE
  }

  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]

  list(
    access_path = "uia-windows+ocr+image+keys",

    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      w <- rpa_wait_window(cis_signin, timeout = 30)
      ctx$signin <- w
      ctx$pid <- info(w)$pid
      cis_check_sandbox(ctx$pid)
      cis_close_explorer(ctx)
      rpa_window_focus(w)
      # The fields sit to the right of their labels.
      u <- wait_word(ctx, "User name", timeout = 15)[1L, ]
      fill(ctx, u$x + u$width + 60L, u$center_y, "cardio1")
      p <- wait_word(ctx, "^Password$", regex = TRUE)[1L, ]
      fill(ctx, u$x + u$width + 60L, p$center_y, cis_password(), secret = TRUE)
      rpa_key_chord("enter")
      cis_until(ctx, function() {
        m <- tryCatch(rpa_window(cis_titles[[ctx$app]], pid = ctx$pid), error = function(e) NULL)
        if (!is.null(m)) ctx$main <- m
        !is.null(ctx$main) && seen(ctx, "Procedure search")
      }, timeout = 40, label = "main window after splash")
    },

    search = function(ctx, proc_no) {
      cis_step(ctx, "search", function() {
        close_save(ctx)
        lab <- wait_word(ctx, "Procedure no.")[1L, ]
        fill(ctx, lab$x + lab$width + 50L, lab$center_y, proc_no)
        rpa_key_chord("enter")
        forget(ctx)
      }, function() ctx$not_found || seen(ctx, "Found at row"))
      !ctx$not_found
    },

    open = function(ctx) {
      cis_step(ctx, "open", function() {
        # Windows OCR often misses the small "Open" button, so double-click the found row,
        # found by its procedure number (which also checks the search picked the right row).
        # The status line's "Open it." is not the button: whole-line match only.
        b <- find(ctx, "^Open$", regex = TRUE, max_age = 0)
        r <- find(ctx, ctx$proc, max_age = 0)
        r <- r[r$y > min(c(Inf, find(ctx, "Procedure no.", max_age = 0)$y)) + 30, , drop = FALSE]
        if (nrow(r)) {
          rpa_mouse_click(r$center_x[1], r$center_y[1], clicks = 2L)
        } else if (nrow(b)) {
          rpa_mouse_click(b$center_x[1], b$center_y[1])
        } else {
          stop(sprintf("neither the row for %s nor the Open button was read", ctx$proc), call. = FALSE)
        }
        forget(ctx)
      }, function() seen(ctx, "Haemodynamics") && !seen(ctx, "Procedure search"))
    },

    tab = function(ctx, t) {
      proof <- c(Procedure = "Cardiologist", Haemodynamics = "Cardiac output",
                 Medications = "Medication 1", Reports = "Report status")[[t]]
      # OCR reads "Medication 1" as "Medication I", and on a retry may not read the selected
      # tab's own label at all: match I/l/1 loosely, and click only if the page is not showing.
      rx <- sprintf("(?<!\\S)%s(?!\\S)", gsub("[Il1]", "[Il1]", proof))
      cis_step(ctx, paste("tab", t), function() {
        forget(ctx)
        if (!seen(ctx, rx, regex = TRUE)) click_word(ctx, t)   # top-most match: the tab strip
      }, function() seen(ctx, rx, regex = TRUE), timeout = 6)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        # The button's "PDF" often comes back as "POF".
        click_word(ctx, "(?<!\\S)Export P[DO0]F", regex = TRUE)
      }, function() nrow(top(ctx, "Save report as")) > 0L, timeout = 8)
    },

    # JFileChooser: a Java-drawn dialog. Type the full path into "File name:" and press Enter.
    save_as = function(ctx, path) {
      sv <- NULL
      cis_until(ctx, function() {
        sv <<- if (nrow(top(ctx, "Save report as"))) window_el(ctx, "Save report as")
        !is.null(sv)
      }, timeout = 15, label = "Save As dialog")
      started <- Sys.time()
      lab <- wait_word(ctx, "^File name", regex = TRUE, where = sv, timeout = 8)[1L, ]
      fill(ctx, lab$x + lab$width + 120L, lab$center_y,
           normalizePath(path, winslash = "\\", mustWork = FALSE), where = sv)
      rpa_key_chord("enter")
      forget(ctx)
      # "already exists. Replace it?" comes up as a JOptionPane; cis_until answers it.
      cis_until(ctx, function() {
        file.exists(path) && file.mtime(path) >= started - 1 && !nrow(top(ctx, "Save report as"))
      }, timeout = 15, label = "PDF on disk")
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        close_save(ctx)
        rpa_click_image(icon, region = win(ctx), timeout = 5)
        forget(ctx)
      }, function() seen(ctx, "Procedure search") && !seen(ctx, "Haemodynamics"))
    },

    # F-pass: what the robot sees must be the record it asked for.
    verify = function(ctx, step) {
      r <- record(ctx)
      if (!nrow(r)) return(invisible(TRUE))
      want <- switch(step,
        open = r$patient_name,
        `tab Haemodynamics` = c(r$lvef, r$cardiac_output),
        `tab Medications` = sub(" .*", "", strsplit(r$medications, ";")[[1]][1]),
        NULL)
      # Label accuracy: of the labels this view draws, how many does one fresh OCR read find?
      labels <- switch(step,
        open = c("Patient", "MRN", "Date of birth", "Sex", "Procedure"),
        `tab Procedure` = c("Procedure", "Date", "Cardiologist", "Missing"),
        `tab Haemodynamics` = c("LVEF", "Aortic pressure", "LVEDP", "Cardiac output"),
        `tab Medications` = "Medication 1",
        `tab Reports` = c("Report status", "Documents", "Export PDF"),
        NULL)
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
      # Which short lines OCR drops depends on the scale ("65 %" is lost at 4 and read at 2
      # and 3), so a value not read is looked for again at the other scales.
      for (sc in c(2, 3)) {
        if (!length(miss)) break
        ctx$ocr_scale <- sc; forget(ctx)
        miss <- miss[!vapply(miss, shown, logical(1))]
        ctx$ocr_scale <- NULL
      }
      if (length(miss)) {
        ev <- cis_evidence(ctx, paste("verify", step), screen(ctx, max_age = 0))
        stop(sprintf("%s: expected '%s' on screen for %s, not read by OCR (see %s)",
                     step, paste(miss, collapse = "', '"), ctx$proc, basename(ev[["dump"]])), call. = FALSE)
      }
      invisible(TRUE)
    }
  )
}

# CardioSys Swing with the Java Access Bridge on (the per-user switch; app started without
# --no-jab). Same app, same flow, but everything inside a window comes from the bridge:
#   - Each top-level window (from UIA, by class and title) is turned into its Java root with
#     rpa_jab_window(); controls are found in rpa_jab_tree() by role, name and description.
#   - Text goes in with rpa_jab_set_text() and is read back with rpa_jab_get_text().
#   - Buttons, tabs and dialog answers are clicked with the mouse at the bounds the bridge
#     reports. Not with the bridge's own action: the JVM runs an action with invokeAndWait, so
#     a button whose handler opens a JOptionPane (Export PDF..., a failed Log in) would hold the
#     bridge until a person closed the dialog.
#   - The login fields have no label attached (no setLabelFor), so their accessible names are
#     empty: they are found by role ("text", "password text"). The search box has one, so it is
#     found by name. Home is an icon-only button whose tooltip is its accessible description.
#   - The procedure grid is a JTable with 2000+ rows; the tree walk does not enter it.
swing_jab_adapter <- function(root) {
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")
  prompts <- c("No procedure found", "Record not filled", "Unsigned report",
               "Session will expire", "Invalid user name", "already exists")
  yes_no <- "Record not filled|Unsigned report|already exists"

  top <- function(ctx, title, class_name = "SunAwtDialog") {
    w <- tryCatch(rpa_windows(), error = function(e) NULL)
    if (is.null(w) || is.null(ctx$pid)) return(w[0, , drop = FALSE])
    w[w$pid == ctx$pid & w$class_name == class_name & w$name == title, , drop = FALSE]
  }
  # The Java root of a top-level window, cached by HWND.
  jroot <- function(ctx, hwnd) {
    key <- paste(hwnd)
    if (is.null(ctx$jab_roots)) ctx$jab_roots <- list()
    if (is.null(ctx$jab_roots[[key]])) ctx$jab_roots[[key]] <- rpa_jab_window(hwnd, timeout = 5)
    ctx$jab_roots[[key]]
  }
  main_root <- function(ctx) jroot(ctx, info(ctx$main)$hwnd)

  # The visible tree of a window, reused for max_age seconds.
  tree <- function(ctx, r = main_root(ctx), max_age = 0.2) {
    key <- paste(rpa_jab_info(r)$hwnd)
    hit <- ctx$jab_cache[[key]]
    if (!is.null(hit) && secs(hit$t) < max_age) return(hit$tree)
    t0 <- Sys.time()
    tr <- rpa_jab_tree(r)
    ctx$jab_ms <- c(ctx$jab_ms, 1000 * secs(t0))
    els <- attr(tr, "elements")
    keep <- grepl("showing", tr$states, fixed = TRUE)
    tr <- tr[keep, , drop = FALSE]
    attr(tr, "elements") <- els[keep]
    if (is.null(ctx$jab_cache)) ctx$jab_cache <- list()
    ctx$jab_cache[[key]] <- list(t = Sys.time(), tree = tr)
    tr
  }
  forget <- function(ctx) ctx$jab_cache <- list()
  pick <- function(tr, role = NULL, name = NULL, description = NULL, regex = FALSE) {
    m <- function(x, want) if (is.null(want)) TRUE else if (regex) grepl(want, x, perl = TRUE) else x == want
    ok <- m(tr$role, role) & (m(tr$name, name) | m(tr$virtual_name, name)) & m(tr$description, description)
    attr(tr, "elements")[which(ok)]
  }
  find <- function(ctx, ..., r = main_root(ctx), max_age = 0.2) pick(tree(ctx, r, max_age), ...)
  wait_el <- function(ctx, ..., r = main_root(ctx), timeout = 5, label = "Java element") {
    out <- NULL
    rpa_wait_for(function() {
      h <- find(ctx, ..., r = r, max_age = 0)
      if (length(h)) { out <<- h[[1]]; TRUE } else NULL
    }, timeout = timeout, interval = 0.05, label = label)
    out
  }
  click <- function(ctx, el) { rpa_jab_click(el); forget(ctx); invisible(el) }
  labels <- function(ctx, r = main_root(ctx), max_age = 0.2) {
    tr <- tree(ctx, r, max_age)
    tr$name[tr$role == "label" & nzchar(tr$name)]
  }
  seen_label <- function(ctx, text, regex = FALSE, r = main_root(ctx), max_age = 0.2) {
    l <- labels(ctx, r, max_age)
    any(if (regex) grepl(text, l, perl = TRUE) else grepl(text, l, fixed = TRUE))
  }
  set_text <- function(ctx, el, text, secret = FALSE) {
    rpa_jab_set_text(el, text, secret = secret)
    if (!secret) {
      got <- rpa_jab_get_text(el)
      if (!identical(got, text)) stop(sprintf("set '%s' but the field reads back '%s'", text, got), call. = FALSE)
    }
    forget(ctx)
  }

  # JOptionPane: a SunAwtDialog captioned "CardioSys". The message is in its labels.
  answer_inpage <- function(ctx) {
    d <- top(ctx, "CardioSys")
    if (!nrow(d)) return(FALSE)
    r <- tryCatch(jroot(ctx, d$hwnd[1]), error = function(e) NULL)
    if (is.null(r)) return(FALSE)
    tr <- tryCatch(tree(ctx, r, max_age = 0), error = function(e) NULL)
    if (is.null(tr)) return(FALSE)
    text <- paste(tr$name[tr$role == "label" & nzchar(tr$name)], collapse = " ")
    if (!nzchar(text)) return(FALSE)
    if (!any(vapply(prompts, grepl, logical(1), x = text, fixed = TRUE))) {
      stop(sprintf("A dialog is still open in the app ('CardioSys': %s); it is not one of CardioSys's prompts, so it was left for a person to answer.",
                   substr(text, 1, 120)), call. = FALSE)
    }
    buttons <- if (grepl(yes_no, text)) c("Yes", "No") else "OK"
    ans <- cis_choose(ctx, text, buttons)
    b <- pick(tr, role = "push button", name = ans)
    if (!length(b)) return(FALSE)
    click(ctx, b[[1]])
    cis_note_dialog(ctx, "joptionpane", text, ans)
    hwnd <- d$hwnd[1]
    ctx$jab_roots[[paste(hwnd)]] <- NULL
    tryCatch(rpa_wait_for(function() !hwnd %in% top(ctx, "CardioSys")$hwnd,
                          timeout = 3, interval = 0.05, label = "dialog to close"), error = function(e) NULL)
    TRUE
  }

  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]
  status_text <- function(ctx) {
    l <- labels(ctx, max_age = 0)
    s <- l[grepl("^(Found at row|No match|Ready)", l)]
    if (length(s)) s[[1]] else ""
  }

  list(
    access_path = "jab",

    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      w <- rpa_wait_window(cis_signin, timeout = 30)
      ctx$signin <- w
      ctx$pid <- info(w)$pid
      cis_check_sandbox(ctx$pid)
      cis_close_explorer(ctx)
      r <- jroot(ctx, info(w)$hwnd)   # fails here, clearly, when the app runs without the bridge
      user <- wait_el(ctx, role = "text", r = r, timeout = 15, label = "user name field")
      set_text(ctx, user, "cardio1")
      pass <- wait_el(ctx, role = "password text", r = r, label = "password field")
      set_text(ctx, pass, cis_password(), secret = TRUE)
      click(ctx, wait_el(ctx, role = "push button", name = "Log in", r = r, label = "Log in button"))
      cis_until(ctx, function() {
        m <- tryCatch(rpa_window(cis_titles[[ctx$app]], class_name = "SunAwtFrame", pid = ctx$pid),
                      error = function(e) NULL)
        if (!is.null(m)) ctx$main <- m
        !is.null(ctx$main) && seen_label(ctx, "Procedure search", max_age = 0)
      }, timeout = 40, label = "main window after splash")
    },

    search = function(ctx, proc_no) {
      cis_step(ctx, "search", function() {
        box <- wait_el(ctx, role = "text", name = "Procedure no.", label = "Procedure no. field")
        set_text(ctx, box, proc_no)
        click(ctx, wait_el(ctx, role = "push button", name = "Search", label = "Search button"))
      }, function() ctx$not_found || grepl("^Found at row", status_text(ctx)))
      !ctx$not_found
    },

    open = function(ctx) {
      cis_step(ctx, "open", function() {
        click(ctx, wait_el(ctx, role = "push button", name = "Open", label = "Open button"))
      }, function() length(find(ctx, role = "page tab list", max_age = 0)) > 0L)
    },

    tab = function(ctx, t) {
      proof <- c(Procedure = "Cardiologist", Haemodynamics = "Cardiac output",
                 Medications = "Medication 1", Reports = "Documents")[[t]]
      cis_step(ctx, paste("tab", t), function() {
        click(ctx, wait_el(ctx, role = "page tab", name = t, label = paste(t, "tab")))
      }, function() seen_label(ctx, proof, max_age = 0), timeout = 6)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        click(ctx, wait_el(ctx, role = "push button", name = "Export PDF...", label = "Export PDF button"))
      }, function() nrow(top(ctx, "Save report as")) > 0L, timeout = 8)
    },

    # JFileChooser: the file name is its one editable text field; then its Save button.
    save_as = function(ctx, path) {
      d <- NULL
      cis_until(ctx, function() {
        d <<- top(ctx, "Save report as")
        nrow(d) > 0L
      }, timeout = 15, label = "Save As dialog")
      started <- Sys.time()
      r <- jroot(ctx, d$hwnd[1])
      box <- NULL
      rpa_wait_for(function() {
        tr <- tree(ctx, r, max_age = 0)
        ok <- tr$role == "text" & grepl("editable", tr$states, fixed = TRUE)
        if (any(ok)) { box <<- attr(tr, "elements")[[which(ok)[1]]]; TRUE } else NULL
      }, timeout = 8, interval = 0.05, label = "file name field")
      set_text(ctx, box, normalizePath(path, winslash = "\\", mustWork = FALSE))
      click(ctx, wait_el(ctx, role = "push button", name = "Save", r = r, label = "Save button"))
      ctx$jab_roots[[paste(d$hwnd[1])]] <- NULL
      cis_until(ctx, function() {
        file.exists(path) && file.mtime(path) >= started - 1 && !nrow(top(ctx, "Save report as"))
      }, timeout = 15, label = "PDF on disk")
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        click(ctx, wait_el(ctx, role = "push button", description = "Home", label = "Home button"))
      }, function() seen_label(ctx, "Procedure search", max_age = 0) &&
        !length(find(ctx, role = "page tab list", max_age = 0)))
    },

    verify = function(ctx, step) {
      r <- record(ctx)
      if (!nrow(r)) return(invisible(TRUE))
      want <- switch(step,
        open = r$patient_name,
        `tab Haemodynamics` = c(r$lvef, r$cardiac_output),
        `tab Medications` = strsplit(r$medications, ";")[[1]][1],
        NULL)
      if (is.null(want)) return(invisible(TRUE))
      l <- labels(ctx, max_age = 0)
      miss <- want[!vapply(want, function(x) any(grepl(x, l, fixed = TRUE)), logical(1))]
      if (length(miss)) stop(sprintf("%s: expected '%s' in the Java labels for %s",
                                     step, paste(miss, collapse = "', '"), ctx$proc), call. = FALSE)
      invisible(TRUE)
    }
  )
}
