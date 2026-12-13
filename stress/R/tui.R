# CardioSys in a terminal: the Textual TUI (tui/cardiosys_tui.py) and the .NET console menu loop
# (console/), each under the console host (conhost.exe) and under Windows Terminal.
#
# What UIA sees is the terminal, not the app:
#   - the window belongs to the terminal host: conhost.exe, or WindowsTerminal.exe (which runs the
#     console in OpenConsole.exe). Its PID is not the app's, so the app's PID is found by walking
#     the process tree down from the host (rpa_process_descendants()), and checked against the PID
#     the app writes in its "start" event;
#   - the screen is one text element with a UIA TextPattern (conhost: the "Text Area" document;
#     Windows Terminal: the TermControl). rpa_text_read() returns it row by row with each row's
#     rectangle, and rpa_text_find() maps a string to its character cell and that cell to pixels.
# So the robot reads the screen as text, types keystrokes and clicks character cells:
#   - Textual takes VT mouse input, so its inputs, buttons and tabs are clicked by cell; its
#     warnings are drawn modal screens, answered by clicking the button word; Save As is a drawn
#     dialog with a path field; Home is the F2 key;
#   - the console twin has nothing to click: it prints a menu and reads a key or a line, and its
#     warnings are boxes printed under the screen, answered with Y, N or Enter.
# Every typed value is read back from the screen before Enter, and after each step the record's
# values are read back from the screen (ad$verify).

tui_adapter <- function(root, app = c("tui", "console"), host = c("conhost", "wt")) {
  app <- match.arg(app)
  host <- match.arg(host)
  tui <- app == "tui"
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")
  prompts <- c("No procedure found", "Record not filled", "Unsigned report",
               "Session will expire", "Wrong user ID", "Could not write", "already exists")
  prompt_re <- paste(prompts, collapse = "|")
  yes_no <- "Record not filled|Unsigned report|already exists"
  # Box-drawing and block characters: Textual's borders, input frames and button edges.
  ink <- "[─-▟]"

  # ---- the screen as text
  read <- function(ctx) {
    s <- rpa_text_read(ctx$te)
    s$raw <- s$text   # padded to the screen width: its length is the column count
    s$text <- sub("\\s+$", "", s$text)
    ctx$scr <- s
    s
  }
  bare <- function(x) trimws(gsub(ink, " ", x))
  seen <- function(ctx, text, fixed = TRUE, s = read(ctx)) any(grepl(text, s$text, fixed = fixed, perl = !fixed))
  last_row <- function(s) { k <- which(nzchar(trimws(s$text))); if (length(k)) max(k) else 0L }
  last_line <- function(s) { k <- last_row(s); if (k) trimws(s$text[k]) else "" }
  # The pixel centre of a character cell: the row's width over its character count. The rows of
  # a terminal are padded to the screen width, so the count is the column count.
  cell <- function(ctx, row, col) {
    r <- ctx$scr[row, ]
    cw <- r$width / max(nchar(r$raw), 1L)
    c(x = round(r$left + (col - 0.5) * cw), y = round(r$top + r$height / 2))
  }
  click_cell <- function(ctx, row, col) {
    xy <- cell(ctx, row, col)
    rpa_mouse_click(xy[["x"]], xy[["y"]])
  }
  # A Textual Input starts a drag selection on mouse-down and extends it on every mouse move until
  # it handles the mouse-up, so a late mouse event may select text just typed and the next key
  # replace it (suspected: 3 of about 200 saves lost the start of the path). Give the click time to
  # finish before typing. This did not stop it entirely; the read-backs after typing are what count.
  # The path the app logged for its last save of this procedure, as the app received it.
  saved_path <- function(ctx) {
    f <- file.path(Sys.getenv("TEMP"), "cardiosys", paste0(ctx$kind, "-events.jsonl"))
    if (!file.exists(f)) return(NA_character_)
    ln <- tail(readLines(f, warn = FALSE, encoding = "UTF-8"), 40)
    ln <- grep(sprintf('"event":"saved","proc_no":"%s"', ctx$proc), ln, value = TRUE, fixed = TRUE)
    if (!length(ln)) return(NA_character_)
    m <- regmatches(ln[length(ln)], regexec('"path":"((?:[^"\\\\]|\\\\.)*)"', ln[length(ln)], perl = TRUE))[[1]]
    if (length(m) == 2L) gsub("\\\\(.)", "\\1", m[2], perl = TRUE) else NA_character_
  }
  click_field <- function(ctx, row, col) {
    click_cell(ctx, row, col)
    Sys.sleep(0.3)
  }
  # Where `text` is: a data frame of row, col (first char), from the latest read.
  where <- function(s, text) {
    out <- data.frame(row = integer(), col = integer())
    for (i in seq_len(nrow(s))) {
      m <- gregexpr(text, s$text[i], fixed = TRUE)[[1]]
      if (m[1] > 0) out <- rbind(out, data.frame(row = i, col = as.integer(m)))
    }
    out
  }
  # A Textual button is three rows tall with its label in the middle row and nothing else on it.
  button <- function(s, label) {
    w <- where(s, label)
    w[bare(s$text[w$row]) == label | grepl(paste0("(^|  )", label, "(  |$)"), bare(s$text[w$row])), , drop = FALSE]
  }
  wait_screen <- function(ctx, pred, timeout = 5, label = "screen") {
    rpa_wait_for(function() if (isTRUE(tryCatch(pred(read(ctx)), error = function(e) FALSE))) TRUE else NULL,
                 timeout = timeout, interval = 0.05, label = label)
    ctx$scr
  }
  focus <- function(ctx) tryCatch(rpa_window_focus(ctx$main), error = function(e) NULL)
  type <- function(ctx, text, secret = FALSE) rpa_type(ctx$main, text, mode = "unicode", secret = secret)
  key <- function(ctx, ...) { focus(ctx); rpa_key_chord(c(...)) }

  evidence <- function(ctx, label, why) {
    dir.create(ctx$log_dir, recursive = TRUE, showWarnings = FALSE)
    f <- file.path(ctx$log_dir, sprintf("%s_%s_%s_screen.txt", ctx$proc, gsub("[^A-Za-z0-9]+", "_", label),
                                        format(Sys.time(), "%Y%m%d_%H%M%S")))
    writeLines(c(sprintf("%s %s: %s", ctx$proc, label, why), "", ctx$scr$text), f, useBytes = TRUE)
    tryCatch(rpa_screenshot(ctx$main, path = sub("_screen.txt$", ".bmp", f)), error = function(e) NULL)
    f
  }
  # Type a value, then read it back from the screen before going on; retype once if it differs.
  typed <- function(ctx, text, shows, secret = FALSE, clear = NULL) {
    for (i in 1:2) {
      if (!is.null(clear)) clear()
      type(ctx, text, secret = secret)
      ok <- tryCatch({ wait_screen(ctx, shows, timeout = 2, label = "typed text on screen"); TRUE },
                     error = function(e) FALSE)
      if (ok) return(invisible(TRUE))
      if (is.null(clear)) break
      message(sprintf("    retype: the screen does not show what was typed (%s)", if (secret) "secret" else text))
    }
    stop(sprintf("read-back: the screen does not show the typed %s", if (secret) "secret" else sQuote(text)), call. = FALSE)
  }

  # ---- warnings
  answer_inpage <- function(ctx) {
    s <- tryCatch(read(ctx), error = function(e) NULL)
    if (is.null(s)) return(FALSE)
    hit <- which(grepl(prompt_re, s$text))
    if (!length(hit)) return(FALSE)
    k <- max(hit)
    text <- bare(s$text[k])
    text <- substr(text, regexpr(prompt_re, text), nchar(text))
    yn <- grepl(yes_no, text)
    ans <- if (yn) "Yes" else "OK"
    if (tui) {
      b <- where(s, ans)
      b <- b[b$row > k & b$row <= k + 6L, , drop = FALSE]
      if (!nrow(b)) return(FALSE)   # still drawing
      click_cell(ctx, b$row[1], b$col[1] + nchar(ans) %/% 2L)
      gone <- tryCatch({ wait_screen(ctx, function(s) !any(grepl(prompt_re, s$text)), timeout = 3,
                                     label = "the warning to close"); TRUE }, error = function(e) FALSE)
      if (!gone) return(FALSE)
    } else {
      # A box printed earlier stays on the screen until the next one is drawn; only a box whose
      # "  >" line is the screen's last line is waiting for an answer.
      if (k + 3L != last_row(s) || last_line(s) != ">") return(FALSE)
      before <- s$text
      if (yn) key(ctx, "y") else key(ctx, "enter")
      tryCatch(wait_screen(ctx, function(s) !identical(s$text, before), timeout = 3,
                           label = "the screen after the answer"), error = function(e) NULL)
    }
    cis_note_dialog(ctx, "prompt", text, ans)
    # Only "not found" for this row's own number counts.
    if (grepl(paste0("No procedure found for ", ctx$proc, "."), text, fixed = TRUE)) ctx$not_found <- TRUE
    TRUE
  }

  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]
  proof <- c(Procedure = "Cardiologist", Haemodynamics = "Cardiac output", Medications = "Medication ",
             Reports = "Documents")

  # ---- launch, PID, login
  exe <- if (tui) Sys.getenv("CIS_PYTHON", file.path(Sys.getenv("USERPROFILE"), "winrpa-tools/pygui/Scripts/python.exe")) else
    file.path(root, "console", "bin", "Release", "net10.0", "CardioSysConsole.exe")
  image <- if (tui) "python.exe" else "CardioSysConsole.exe"

  list(
    access_path = sprintf("%s+textpattern+%s", host, if (tui) "cells+keys" else "keys"),

    launch = function(ctx, root, direct) {
      o <- ctx$opts
      a <- c(if (tui) normalizePath(file.path(root, "tui", "cardiosys_tui.py"), winslash = "\\"),
             "--chaos", format(o$chaos), if (!is.na(o$seed)) c("--seed", o$seed), if (isTRUE(o$fast)) "--fast")
      x <- normalizePath(exe, winslash = "\\", mustWork = TRUE)
      ctx$launched <- Sys.time()
      if (host == "conhost") {
        # Started from a console process, conhost.exe would attach to the caller's console (a
        # pseudoconsole passthrough); "start" gives it a window of its own.
        system2("cmd.exe", c("/c", "start", '""', "conhost.exe", shQuote(x), a), wait = FALSE)
      } else {
        # wt.exe started from Rscript does not open a window; from PowerShell it does.
        q <- function(v) paste0("'", gsub("'", "''", v), "'")
        system2("powershell.exe", c("-NoProfile", "-Command",
          shQuote(sprintf("Start-Process wt.exe -ArgumentList %s", paste(q(c("-w", "new", x, a)), collapse = ",")))),
          wait = FALSE)
      }
    },

    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      w <- rpa_wait_window(cis_signin, timeout = 30)
      ctx$main <- w
      ctx$host_pid <- info(w)$pid
      ctx$host_image <- { p <- rpa_processes(); p$name[p$pid == ctx$host_pid][1] }
      # The app's PID through the process tree: the deepest process with the app's image under the
      # host (the pygui venv's python.exe is a launcher that starts the real interpreter).
      d <- NULL
      rpa_wait_for(function() {
        d <<- rpa_process_descendants(ctx$host_pid)
        d <<- d[tolower(d$name) == tolower(image), , drop = FALSE]
        if (nrow(d)) TRUE else NULL
      }, timeout = 10, label = sprintf("%s under the terminal host", image))
      d <- d[d$depth == max(d$depth), , drop = FALSE]
      ev <- NULL
      logged <- NA_integer_
      tryCatch(rpa_wait_for(function() {
        ev <<- cis_events(ctx$kind, ctx$launched)
        st <- ev[ev$event == "start", , drop = FALSE]
        if (nrow(st)) TRUE else NULL
      }, timeout = 10, label = "the app's start event"), error = function(e) NULL)
      f <- file.path(Sys.getenv("TEMP"), "cardiosys", paste0(ctx$kind, "-events.jsonl"))
      if (file.exists(f)) {
        ln <- grep('"event":"start"', readLines(f, warn = FALSE, encoding = "UTF-8"), value = TRUE)
        m <- regmatches(ln, regexec('"pid":"([0-9]+)"', ln))
        if (length(m) && length(m[[length(m)]]) == 2L) logged <- as.integer(m[[length(m)]][2])
      }
      ctx$pid <- if (nrow(d) == 1L) d$pid else if (!is.na(logged) && logged %in% d$pid) logged else d$pid[1]
      ctx$pid_check <- if (is.na(logged)) "no start event" else if (identical(as.integer(ctx$pid), logged)) "matches log" else
        sprintf("tree %d, log %d", ctx$pid, logged)
      message(sprintf("  window pid %d (%s) -> app pid %d via the process tree (%s)", ctx$host_pid,
                      ctx$host_image, ctx$pid, ctx$pid_check))
      if (!identical(as.integer(ctx$pid), logged)) stop("the process tree and the app's log disagree on its PID", call. = FALSE)
      cis_check_sandbox(ctx$pid)
      ctx$te <- if (host == "conhost") rpa_wait_find(w, automation_id = "Text Area", timeout = 10) else
        rpa_wait_find(w, class_name = "TermControl", timeout = 10)
      focus(ctx)
      if (tui) {
        s <- wait_screen(ctx, function(s) seen(ctx, "Password", s = s), timeout = 20, label = "the sign-in form")
        u <- where(s, "User ID")[1, ]
        click_field(ctx, u$row + 2L, u$col + 4L)
        typed(ctx, "cardio1", function(s) grepl("cardio1", s$text[u$row + 2L], fixed = TRUE))
        p <- where(s, "Password")[1, ]
        click_field(ctx, p$row + 2L, p$col + 4L)
        typed(ctx, cis_password(), function(s) lengths(regmatches(s$text[p$row + 2L], gregexpr("•", s$text[p$row + 2L]))) == nchar(cis_password()),
              secret = TRUE)
        b <- button(read(ctx), "Log in")
        click_cell(ctx, b$row[1], b$col[1] + 2L)
      } else {
        wait_screen(ctx, function(s) last_line(s) == "User ID:", timeout = 20, label = "the User ID prompt")
        typed(ctx, "cardio1", function(s) last_line(s) == "User ID: cardio1")
        key(ctx, "enter")
        wait_screen(ctx, function(s) last_line(s) == "Password:", label = "the Password prompt")
        typed(ctx, cis_password(), function(s) last_line(s) == paste("Password:", strrep("*", nchar(cis_password()))),
              secret = TRUE)
        key(ctx, "enter")
      }
      cis_until(ctx, function() seen(ctx, "Procedure search"), timeout = 40, label = "the search screen after the splash")
    },

    search = function(ctx, proc_no) {
      cis_step(ctx, "search", function() {
        focus(ctx)
        if (tui) {
          s <- read(ctx)
          l <- where(s, "Procedure no.")
          l <- l[which.min(l$row), ]   # the label, not the results table's heading below it
          click_field(ctx, l$row, l$col + nchar("Procedure no.") + 6L)
          # The field must hold the number and nothing else: text left in it would make the app
          # search for something else (and answer "No procedure found" for it).
          typed(ctx, proc_no, function(s) {
            w <- strsplit(bare(s$text[l$row]), "\\s+")[[1]]
            any(w == proc_no) && !any(grepl(proc_no, w, fixed = TRUE) & w != proc_no)
          }, clear = function() { key(ctx, "home"); key(ctx, "ctrl", "k") })
        } else {
          wait_screen(ctx, function(s) last_line(s) == "Procedure no.:", label = "the Procedure no. prompt")
          typed(ctx, proc_no, function(s) last_line(s) == paste("Procedure no.:", proc_no))
        }
        key(ctx, "enter")
      }, function() ctx$not_found || seen(ctx, "1 procedure found"))
      !ctx$not_found
    },

    open = function(ctx) {
      cis_step(ctx, "open", function() {
        focus(ctx)
        if (tui) {
          b <- button(read(ctx), "Open")
          if (!nrow(b)) stop("no Open button on the screen", call. = FALSE)
          click_cell(ctx, b$row[1], b$col[1] + 1L)
        } else {
          wait_screen(ctx, function(s) startsWith(last_line(s), "[O] Open"), label = "the Open prompt")
          key(ctx, "o")
        }
      }, function() seen(ctx, "Haemodynamics") && !seen(ctx, "Procedure search"))
    },

    tab = function(ctx, t) {
      cis_step(ctx, paste("tab", t), function() {
        focus(ctx)
        if (tui) {
          s <- read(ctx)
          bar <- which(grepl("Haemodynamics", s$text, fixed = TRUE) & grepl("Medications", s$text, fixed = TRUE))
          if (!length(bar)) stop("no tab bar on the screen", call. = FALSE)
          w <- where(s, t)
          w <- w[w$row == bar[1], , drop = FALSE]
          click_cell(ctx, w$row[1], w$col[1] + nchar(t) %/% 2L)
        } else {
          wait_screen(ctx, function(s) last_line(s) %in% c("Choice >", "Choice > E"), label = "the record menu")
          key(ctx, as.character(match(t, c("Summary", "Procedure", "Haemodynamics", "Medications", "Reports"))))
        }
      }, function() {
        s <- read(ctx)
        seen(ctx, proof[[t]], s = s) && (tui || seen(ctx, paste("----", t, "----"), s = s))
      }, timeout = 6)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        focus(ctx)
        if (tui) {
          b <- button(read(ctx), "Export PDF...")
          if (!nrow(b)) stop("no Export PDF... button on the screen", call. = FALSE)
          click_cell(ctx, b$row[1], b$col[1] + 4L)
        } else {
          key(ctx, "e")
        }
      }, function() {
        s <- read(ctx)
        if (tui) seen(ctx, "Save report as", s = s) && seen(ctx, "File name:", s = s)
        else startsWith(last_line(s), "File name (Enter")
      }, timeout = 8)
    },

    # Save As is drawn by the app: a path field (Textual) or a prompt line (console).
    save_as = function(ctx, target) {
      target <- normalizePath(target, winslash = "\\", mustWork = FALSE)
      before <- if (file.exists(target)) file.mtime(target) else as.POSIXct(0, origin = "1970-01-01")
      cis_step(ctx, "save", function() {
        focus(ctx)
        if (tui) {
          s <- read(ctx)
          l <- where(s, "File name:")
          if (!nrow(l)) stop("Save As is not on screen", call. = FALSE)
          l <- l[1, ]
          click_field(ctx, l$row + 2L, l$col + 4L)
          # The field scrolls: it shows the end of a path longer than itself, next to the cursor.
          # The end alone missed a path that lost its first characters, so after the end is
          # checked, Home scrolls back and the start is checked as well.
          shown <- function(s) trimws(sub(sprintf("^.*%s(.*)%s.*$", "▊", "▎"), "\\1", s$text[l$row + 2L]))
          ends <- function(s) { v <- shown(s); nchar(v) >= 20L && endsWith(target, v) }
          starts <- function(s) { v <- shown(s); nchar(v) >= 20L && startsWith(target, v) }
          ok <- FALSE
          for (i in 1:2) {
            key(ctx, "home"); key(ctx, "ctrl", "k")
            type(ctx, target)
            ok <- tryCatch({
              wait_screen(ctx, ends, timeout = 2, label = "the end of the path")
              key(ctx, "home")
              wait_screen(ctx, starts, timeout = 2, label = "the start of the path")
              TRUE
            }, error = function(e) FALSE)
            if (ok) break
            message(sprintf("    retype: the field does not show the typed path (%s)", shown(ctx$scr)))
          }
          if (!ok) stop("read-back: the field does not show the typed path", call. = FALSE)
        } else {
          s <- read(ctx)
          k <- max(which(startsWith(trimws(s$text), "File name (Enter")))
          # A long path wraps; the rows are padded to the screen width, so they join exactly.
          typed(ctx, target, function(s) {
            raw <- rpa_text_read(ctx$te)$text
            grepl(target, paste(raw[k:length(raw)], collapse = ""), fixed = TRUE)
          })
        }
        key(ctx, "enter")
      }, function() {
        # The logged path must be the typed one exactly: "\Users\..." with a lost "C:" still
        # lands on the right file, and would otherwise pass unnoticed.
        file.exists(target) && file.mtime(target) > before && seen(ctx, paste("Saved", basename(target))) &&
          !seen(ctx, "File name") && identical(saved_path(ctx), target)
      }, timeout = 10)
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        focus(ctx)
        s <- read(ctx)
        # Leave a Save As left open by a failed step first.
        if (tui && seen(ctx, "Save report as", s = s)) {
          b <- button(s, "Cancel")
          if (nrow(b)) click_cell(ctx, b$row[1], b$col[1] + 2L)
          Sys.sleep(0.3)
        } else if (!tui && startsWith(last_line(s), "File name (Enter")) {
          type(ctx, "-"); key(ctx, "enter"); Sys.sleep(0.3)
        }
        if (tui) key(ctx, "f2") else key(ctx, "h")
      }, function() seen(ctx, "Procedure search") && !seen(ctx, "Haemodynamics"))
    },

    # The record's values, read back from the screen after each step.
    verify = function(ctx, step) {
      r <- record(ctx)
      want <- switch(step,
        search = c(r$proc_no, r$patient_name),
        open = c(r$patient_name, r$mrn, r$dob, r$proc_no),
        `tab Procedure` = c(r$procedure, r$proc_date, r$cardiologist),
        `tab Haemodynamics` = c(r$lvef, r$ao_pressure, r$lv_edp, r$cardiac_output),
        `tab Medications` = trimws(strsplit(r$medications, ";")[[1]]),
        `tab Reports` = paste0(r$proc_no, "_cath_report.pdf"),
        NULL)
      if (!length(want)) return(invisible(TRUE))
      ok <- tryCatch({
        cis_until(ctx, function() {
          s <- read(ctx)
          all(vapply(want, function(v) seen(ctx, v, s = s), TRUE))
        }, timeout = 3, label = paste("the record's values after", step))
        TRUE
      }, error = function(e) FALSE)
      ctx$readbacks <- (if (is.null(ctx$readbacks)) 0L else ctx$readbacks) + 1L
      if (!ok) {
        miss <- want[!vapply(want, function(v) seen(ctx, v, s = ctx$scr), TRUE)]
        f <- evidence(ctx, paste("verify", step), paste("not on screen:", paste(miss, collapse = "; ")))
        stop(sprintf("read-back after %s: not on screen: %s (screen saved to %s)", step,
                     paste(miss, collapse = "; "), basename(f)), call. = FALSE)
      }
      invisible(TRUE)
    },

    # The app is stopped by its PID; Windows Terminal then keeps the tab open, so close the window.
    close = function(ctx) {
      if (host == "wt" && !is.null(ctx$main)) try(rpa_window_close(ctx$main), silent = TRUE)
    },

    report = function(ctx) {
      cat(sprintf("  terminal host: %s (window pid %s), app pid %s via the process tree (%s); %d screen read-backs\n",
                  ctx$host_image %||% "?", ctx$host_pid %||% "?", ctx$pid, ctx$pid_check %||% "-",
                  ctx$readbacks %||% 0L))
    }
  )
}
