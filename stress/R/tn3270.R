# CardioSys on a 3270 green screen (tn3270/cardiosys_3270.py, a TN3270 host on 127.0.0.1), driven
# through two emulators from the x3270 family:
#   - s3270: the scripting emulator. No window: R talks to it over its stdin and stdout (processx),
#     one action per line, and reads the 24x80 screen buffer back with Ascii() and ReadBuffer();
#   - wc3270: the interactive Windows emulator, in a console window. winrpa reads that console's
#     text through the UIA TextPattern and types with the keyboard, as a person would.
# A 3270 screen is a buffer of fields, not controls: protected labels and unprotected input fields,
# with the keyboard locked from each AID key (Enter, PF1-PF24, Clear) until the host writes back.
# So the robot finds an input field by the label before it, moves the cursor there, erases it,
# types, and reads the field back from the buffer before it presses Enter; it waits for the
# keyboard to unlock after every AID key. The password field is non-display: only its length is
# read back. After each step the record's values are read back from the screen (ad$verify).

tn3270_adapter <- function(root, backend = c("s3270", "wc3270"), port = 3270L) {
  backend <- match.arg(backend)
  if (!requireNamespace("processx", quietly = TRUE)) stop("the tn3270 adapter needs the processx package", call. = FALSE)
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")
  prompts <- c("No procedure found", "Record not filled", "Unsigned report",
               "Session will expire", "Wrong user ID", "Could not write", "already exists")
  prompt_re <- paste(prompts, collapse = "|")
  yes_no <- "Record not filled|Unsigned report|already exists"
  tools_dir <- Sys.getenv("CIS_X3270", file.path(Sys.getenv("USERPROFILE"), "winrpa-tools", "x3270"))
  python <- Sys.getenv("CIS_PYTHON3270", "C:/Python314/python.exe")
  COLS <- 80L

  # A classed error, so a caller can tell a dead host from a step that did not take.
  # A closed connection or an emulator that has exited is also a cis_session_lost: the runner then
  # stops the run instead of failing each later row.
  fail <- function(class, fmt, ...) {
    lost <- if (class %in% c("cis_tn3270_disconnected", "cis_tn3270_emulator_gone")) "cis_session_lost"
    stop(structure(class = c(class, lost, "cis_tn3270_error", "error", "condition"),
                   list(message = sprintf(fmt, ...), call = NULL)))
  }

  # For a wait that may give up: a lost session is passed on, anything else gives `value`.
  soft <- function(e, value) if (inherits(e, "cis_session_lost")) stop(e) else value

  # ---- s3270 over pipes: one action per line; the reply is "data:" lines, a status line, then
  # "ok" or "error".
  emu_cmd <- function(ctx, cmd, timeout = 10) {
    p <- ctx$emu
    if (is.null(p) || !p$is_alive()) fail("cis_tn3270_emulator_gone", "s3270 is not running (action %s)", cmd)
    p$write_input(paste0(cmd, "\n"))
    data <- character()
    status <- ""
    t0 <- Sys.time()
    repeat {
      if (!length(ctx$emu_buf)) {
        if (secs(t0) > timeout)
          fail("cis_tn3270_emulator_timeout", "s3270 did not answer %s within %.0f s", cmd, timeout)
        p$poll_io(100L)
        ctx$emu_buf <- p$read_output_lines()
        if (!length(ctx$emu_buf) && !p$is_alive()) fail("cis_tn3270_emulator_gone", "s3270 exited during %s", cmd)
        next
      }
      ln <- ctx$emu_buf[1]
      ctx$emu_buf <- ctx$emu_buf[-1]
      if (ln %in% c("ok", "error")) break
      if (startsWith(ln, "data: ") || ln == "data:") data <- c(data, substring(ln, 7L)) else status <- ln
    }
    st <- strsplit(status, " ", fixed = TRUE)[[1]]
    ctx$status <- st
    # The connection field is C(host) while connected and N when not.
    if (length(st) >= 4L && st[4] == "N" && !startsWith(cmd, "Connect") && !cmd %in% c("Quit()", "Disconnect()"))
      fail("cis_tn3270_disconnected", "the 3270 host closed the connection (action %s)", cmd)
    list(ok = ln == "ok", data = data, status = st)
  }
  emu <- function(ctx, cmd, timeout = 10) {
    r <- emu_cmd(ctx, cmd, timeout)
    if (!r$ok) fail("cis_tn3270_action_failed", "s3270 %s: %s", cmd, paste(r$data, collapse = " "))
    r
  }
  # s3270 reads backslash escapes inside a quoted String() argument.
  quote_str <- function(x) paste0('"', gsub('(["\\\\])', "\\\\\\1", x), '"')
  # Wait for the keyboard to unlock: the host has written its reply.
  unlocked <- function(ctx, timeout = 10, after = "the last key") {
    r <- emu_cmd(ctx, sprintf("Wait(%d,Unlock)", as.integer(timeout)), timeout + 5)
    if (!r$ok) fail("cis_tn3270_keyboard_locked", "the keyboard is still locked %d s after %s", as.integer(timeout), after)
    invisible(TRUE)
  }
  aid <- function(ctx, key, wait = 10) {
    unlocked(ctx, 10, "the previous key")
    emu(ctx, key)
    unlocked(ctx, wait, key)
  }

  # ---- the screen
  read <- function(ctx) {
    r <- emu(ctx, "Ascii()")
    ctx$scr <- r$data
    ctx$reads <- (ctx$reads %||% 0L) + 1L
    r$data
  }
  seen <- function(ctx, text, s = read(ctx)) any(grepl(text, s, fixed = TRUE))
  # The buffer, position by position: each item is a character's code, or SF(c0=xx) where a field
  # attribute byte sits. Unprotected fields are those whose attribute has bit 0x20 clear.
  buffer <- function(ctx) {
    items <- unlist(strsplit(trimws(emu(ctx, "ReadBuffer(Ascii)")$data), " +"))
    sf <- startsWith(items, "SF(")
    attr <- ifelse(sf, strtoi(sub("^SF\\(c0=([0-9a-fA-F]{2}).*$", "\\1", items), 16L), NA_integer_)
    code <- ifelse(sf, NA_integer_, strtoi(items, 16L))
    data.frame(pos = seq_along(items) - 1L, sf = sf, attr = attr, code = code)
  }
  fields <- function(b) {
    s <- which(b$sf)
    if (!length(s)) return(data.frame(start = integer(), len = integer(), attr = integer()))
    nxt <- c(s[-1], nrow(b) + s[1])        # the buffer wraps
    out <- data.frame(start = b$pos[s] + 1L, len = nxt - s - 1L, attr = b$attr[s])
    out[bitwAnd(out$attr, 0x20L) == 0L & out$len > 0L, , drop = FALSE]
  }
  field_text <- function(b, f) {
    v <- b$code[(f$start + seq_len(f$len) - 1L) %% nrow(b) + 1L]
    v <- v[!is.na(v) & v != 0L]
    trimws(intToUtf8(v))
  }
  # The first input field after a label on the screen.
  field_after <- function(ctx, label, b = buffer(ctx)) {
    s <- read(ctx)
    hit <- which(grepl(label, s, fixed = TRUE))
    if (!length(hit)) fail("cis_tn3270_no_field", "no '%s' on the screen", label)
    at <- (hit[1] - 1L) * COLS + regexpr(label, s[hit[1]], fixed = TRUE)[1] - 1L
    f <- fields(b)
    f <- f[f$start > at, , drop = FALSE]
    if (!nrow(f)) fail("cis_tn3270_no_field", "no input field after '%s'", label)
    f[1, ]
  }
  cursor <- function(ctx) { st <- emu(ctx, "Query(Cursor)")$data; as.integer(strsplit(st, " ")[[1]]) }
  # Erase the field, type, and read the field back from the buffer; retype once if it differs.
  # A non-display field (the password) is checked by length only.
  put <- function(ctx, label, value, secret = FALSE) {
    for (i in 1:2) {
      f <- field_after(ctx, label)
      unlocked(ctx, 10, "the previous key")
      emu(ctx, sprintf("MoveCursor(%d,%d)", f$start %/% COLS, f$start %% COLS))
      emu(ctx, "EraseEOF()")
      emu(ctx, sprintf("String(%s)", quote_str(value)))
      b <- buffer(ctx)
      g <- fields(b)
      g <- g[g$start == f$start, , drop = FALSE]
      ok <- nrow(g) == 1L && if (secret) {
        v <- b$code[(g$start + seq_len(g$len) - 1L) %% nrow(b) + 1L]
        sum(!is.na(v) & v != 0L) == nchar(value) &&
          identical(sum(cursor(ctx) * c(COLS, 1L)), f$start + nchar(value))
      } else identical(field_text(b, g), value)
      ctx$readbacks <- (ctx$readbacks %||% 0L) + 1L
      if (ok) return(invisible(TRUE))
      message(sprintf("    retype: the field after '%s' does not hold what was typed (%s)", label,
                      if (secret) "secret" else value))
    }
    fail("cis_tn3270_readback", "read-back: the field after '%s' does not hold the typed %s", label,
         if (secret) "secret" else sQuote(value))
  }

  evidence <- function(ctx, label, why = "") {
    dir.create(ctx$log_dir, recursive = TRUE, showWarnings = FALSE)
    stem <- file.path(ctx$log_dir, sprintf("%s_%s_%s", ctx$proc, gsub("[^A-Za-z0-9]+", "_", label),
                                            format(Sys.time(), "%Y%m%d_%H%M%S")))
    s <- tryCatch(read(ctx), error = function(e) ctx$scr)
    writeLines(c(sprintf("%s %s: %s", ctx$proc, label, why), paste("status:", paste(ctx$status, collapse = " ")), "",
                 s), paste0(stem, "_screen.txt"), useBytes = TRUE)
    # The screen as the emulator renders it (fields, intensity, colour), for a person to look at.
    try(emu_cmd(ctx, sprintf("PrintText(html,file,%s)", normalizePath(paste0(stem, "_screen.html"), winslash = "/",
                                                                      mustWork = FALSE))), silent = TRUE)
    paste0(stem, "_screen.txt")
  }

  saved_path <- function(ctx) {
    f <- file.path(Sys.getenv("TEMP"), "cardiosys", paste0(ctx$kind, "-events.jsonl"))
    if (!file.exists(f)) return(NA_character_)
    ln <- tail(readLines(f, warn = FALSE, encoding = "UTF-8"), 40)
    ln <- grep(sprintf('"event":"saved","proc_no":"%s"', ctx$proc), ln, value = TRUE, fixed = TRUE)
    if (!length(ln)) return(NA_character_)
    m <- regmatches(ln[length(ln)], regexec('"path":"((?:[^"\\\\]|\\\\.)*)"', ln[length(ln)], perl = TRUE))[[1]]
    if (length(m) == 2L) gsub("\\\\(.)", "\\1", m[2], perl = TRUE) else NA_character_
  }

  # ---- wc3270: the same steps through the console window. The console's TextPattern gives the
  # whole buffer as one run of 80-column rows: the emulator's menu bar, a blank row, the 24 screen
  # rows and the operator information area (OIA), which shows a keyboard lock as an "X" and the
  # cursor as row/column (1-based). Nothing is read from the emulator but that text: input fields
  # are reached with Tab, checked against the cursor in the OIA, and typed values are read back
  # from the screen. Every key goes to the console window only after UIA reports that the window
  # has the keyboard focus; if it has not, the step stops rather than type into another window.
  if (backend == "wc3270") {
    wc_title <- "CardioSys - 3270 (wc3270)"
    # wc3270 exited 0.3 s after the host was killed, and its console window with it. An exited
    # wc3270 is told apart from one that crashed by whether the host still takes connections.
    # The answer is kept: the step's retries then fail at once instead of asking again.
    emu_alive <- function(ctx) is.null(ctx$emu_pid) || ctx$emu_pid %in% rpa_processes()$pid
    emu_gone <- function(ctx) {
      if (is.null(ctx$wc_lost)) ctx$wc_lost <- tryCatch({
        up <- tryCatch({
          con <- suppressWarnings(socketConnection("127.0.0.1", port, open = "r+b", timeout = 1))
          close(con); TRUE
        }, error = function(e) FALSE)
        if (!up) fail("cis_tn3270_disconnected", "the 3270 host at 127.0.0.1:%d does not accept connections, and wc3270 (pid %d) has exited", port, ctx$emu_pid)
        fail("cis_tn3270_emulator_gone", "wc3270 (pid %d) is not running; the host still accepts connections", ctx$emu_pid)
      }, cis_tn3270_error = function(e) e)
      stop(ctx$wc_lost)
    }
    # Console text that is not the 3270 screen may be wc3270 closing: look again for a moment.
    bad_text <- function(ctx, fmt, ...) {
      for (k in 1:4) { if (!emu_alive(ctx)) emu_gone(ctx); Sys.sleep(0.1) }
      fail("cis_tn3270_console_text", fmt, ...)
    }
    read_all <- function(ctx) {
      if (!emu_alive(ctx)) emu_gone(ctx)
      s <- tryCatch(paste(rpa_text_read(ctx$te)$text, collapse = ""),
                    error = function(e) bad_text(ctx, "the wc3270 console text cannot be read: %s", conditionMessage(e)))
      n <- nchar(s) %/% COLS
      rows <- substring(s, (seq_len(n) - 1L) * COLS + 1L, seq_len(n) * COLS)
      if (n != 27L) bad_text(ctx, "the console shows %d rows, not the 3270 screen", n)
      ctx$oia <- rows[n]
      ctx$status <- ctx$oia
      rows[3:26]
    }
    read <- function(ctx) {
      s <- read_all(ctx)
      ctx$scr <- s
      ctx$reads <- (ctx$reads %||% 0L) + 1L
      s
    }
    cursor <- function(ctx) {
      m <- regmatches(ctx$oia, regexec("([0-9]{3})/([0-9]{3})\\s*\\|?\\s*$", ctx$oia))[[1]]
      if (length(m) != 3L) bad_text(ctx, "no cursor position in the status line")
      c(as.integer(m[2]) - 1L, as.integer(m[3]) - 1L)
    }
    addr <- function(ctx) { read(ctx); rc <- cursor(ctx); rc[1] * COLS + rc[2] }
    locked <- function(ctx) grepl("(^|\\s)X(\\s|$)", ctx$oia)
    owns_focus <- function(ctx) {
      f <- tryCatch(rpa_focused(), error = function(e) NULL)
      !is.null(f) && identical(as.integer(rpa_element_info(f)$pid), as.integer(ctx$host_pid))
    }
    keys <- function(ctx, ...) {
      if (!owns_focus(ctx)) {
        try(rpa_window_focus(ctx$main), silent = TRUE)
        Sys.sleep(0.1)
        if (!owns_focus(ctx)) fail("cis_tn3270_focus_lost", "the wc3270 window does not have the keyboard focus")
      }
      k <- c(...)
      if (length(k)) rpa_key_chord(k)
      invisible(TRUE)
    }
    typein <- function(ctx, text, secret = FALSE) {
      keys(ctx)   # the focus check only
      rpa_type(ctx$main, text, mode = "unicode", secret = secret)
    }
    unlocked <- function(ctx, timeout = 10, after = "the last key") {
      ok <- tryCatch({
        rpa_wait_for(function() { read(ctx); if (!locked(ctx)) TRUE else NULL }, timeout = timeout,
                     interval = 0.05, label = "keyboard unlock")
        TRUE
      }, error = function(e) soft(e, FALSE))
      if (!ok) fail("cis_tn3270_keyboard_locked", "the keyboard is still locked %d s after %s", as.integer(timeout), after)
      invisible(TRUE)
    }
    pf_key <- function(k) {
      if (k == "Enter()") return("enter")
      n <- as.integer(sub("^PF\\(([0-9]+)\\)$", "\\1", k))
      if (is.na(n)) fail("cis_tn3270_action_failed", "no key for %s", k)
      if (n <= 12L) sprintf("f%d", n) else c("shift", sprintf("f%d", n - 12L))
    }
    aid <- function(ctx, key, wait = 10) {
      unlocked(ctx, 10, "the previous key")
      before <- c(ctx$scr, ctx$oia)
      do.call(keys, c(list(ctx), as.list(pf_key(key))))
      # The emulator locks the keyboard as it sends the key; wait for that or a new screen, then
      # for the host's reply to unlock it.
      tryCatch(rpa_wait_for(function() { s <- read(ctx); if (locked(ctx) || !identical(c(s, ctx$oia), before)) TRUE else NULL },
                            timeout = 2, interval = 0.03, label = "the key to take"), error = function(e) soft(e, NULL))
      unlocked(ctx, wait, key)
    }
    # The screen as one string, 80 characters a row (formatC(width = -80) padded these rows to 88).
    lin <- function(s) paste(substr(paste0(s, strrep(" ", COLS)), 1L, COLS), collapse = "")
    # The input field after a label: the first Tab stop after it. Tab stops are found once per
    # label by stepping round the fields with Tab and reading the cursor.
    field_at <- function(ctx, label) {
      s <- read(ctx)
      hit <- which(grepl(label, s, fixed = TRUE))
      if (!length(hit)) fail("cis_tn3270_no_field", "no '%s' on the screen", label)
      at <- (hit[1] - 1L) * COLS + regexpr(label, s[hit[1]], fixed = TRUE)[1] - 1L
      key_ <- paste(label, at)
      if (!is.null(ctx$wc_stops[[key_]])) return(ctx$wc_stops[[key_]])
      stops <- addr(ctx)
      for (i in 1:12) {
        keys(ctx, "tab")
        a <- NA_integer_
        tryCatch(rpa_wait_for(function() { a <<- addr(ctx); if (!a %in% stops) TRUE else NULL },
                              timeout = 0.6, interval = 0.03, label = "Tab"), error = function(e) soft(e, NULL))
        if (is.na(a) || a %in% stops) break
        stops <- c(stops, a)
      }
      after <- stops[stops > at]
      if (!length(after)) fail("cis_tn3270_no_field", "no input field after '%s'", label)
      ctx$wc_stops[[key_]] <- min(after)
      min(after)
    }
    goto_field <- function(ctx, target) {
      for (i in 1:13) {
        if (addr(ctx) == target) return(invisible(TRUE))
        cur <- ctx$oia
        keys(ctx, "tab")
        tryCatch(rpa_wait_for(function() { read(ctx); if (!identical(ctx$oia, cur)) TRUE else NULL },
                              timeout = 0.6, interval = 0.03, label = "Tab"), error = function(e) soft(e, NULL))
      }
      fail("cis_tn3270_no_field", "Tab does not reach the field at row %d column %d", target %/% COLS + 1L, target %% COLS + 1L)
    }
    put <- function(ctx, label, value, secret = FALSE) {
      for (i in 1:2) {
        unlocked(ctx, 10, "the previous key")
        target <- field_at(ctx, label)
        goto_field(ctx, target)
        keys(ctx, "shift", "end")   # EraseEOF
        typein(ctx, value, secret = secret)
        n <- nchar(value)
        ok <- tryCatch({
          rpa_wait_for(function() {
            l <- lin(read(ctx))
            a <- cursor(ctx); a <- a[1] * COLS + a[2]
            hit <- if (secret) a == target + n && !grepl(value, l, fixed = TRUE) else
              substr(l, target + 1L, target + n) == value && substr(l, target + n + 1L, target + n + 1L) %in% c(" ", "")
            if (hit) TRUE else NULL
          }, timeout = 2, interval = 0.05, label = "typed text on screen")
          TRUE
        }, error = function(e) soft(e, FALSE))
        ctx$readbacks <- (ctx$readbacks %||% 0L) + 1L
        if (ok) return(invisible(TRUE))
        message(sprintf("    retype: the field after '%s' does not show what was typed (%s)", label,
                        if (secret) "secret" else value))
      }
      fail("cis_tn3270_readback", "read-back: the field after '%s' does not show the typed %s", label,
           if (secret) "secret" else sQuote(value))
    }
    evidence <- function(ctx, label, why = "") {
      dir.create(ctx$log_dir, recursive = TRUE, showWarnings = FALSE)
      stem <- file.path(ctx$log_dir, sprintf("%s_%s_%s", ctx$proc, gsub("[^A-Za-z0-9]+", "_", label),
                                              format(Sys.time(), "%Y%m%d_%H%M%S")))
      s <- tryCatch(read(ctx), error = function(e) ctx$scr)
      writeLines(c(sprintf("%s %s: %s", ctx$proc, label, why), paste("status line:", ctx$oia), "", s),
                 paste0(stem, "_screen.txt"), useBytes = TRUE)
      tryCatch(rpa_screenshot(ctx$main, path = paste0(stem, ".bmp")), error = function(e) NULL)
      paste0(stem, "_screen.txt")
    }
    connect <- function(ctx) {
      exe <- normalizePath(file.path(tools_dir, "wc3270.exe"), winslash = "\\", mustWork = TRUE)
      # Started from a console process, conhost.exe would attach to the caller's console; "start"
      # gives it a window of its own.
      system2("cmd.exe", c("/c", "start", '""', "conhost.exe", shQuote(exe), "-model", "3278-2",
                           "-title", shQuote(wc_title), "127.0.0.1", as.character(port)), wait = FALSE)
      w <- rpa_wait_window(wc_title, timeout = 15)
      ctx$main <- w
      ctx$host_pid <- rpa_element_info(w)$pid
      d <- NULL
      rpa_wait_for(function() {
        d <<- rpa_process_descendants(ctx$host_pid)
        d <<- d[tolower(d$name) == "wc3270.exe", , drop = FALSE]
        if (nrow(d)) TRUE else NULL
      }, timeout = 10, label = "wc3270.exe under the console host")
      ctx$emu_pid <- d$pid[1]
      ctx$te <- rpa_wait_find(w, automation_id = "Text Area", timeout = 10)
      ctx$emu_version <- "wc3270 (x3270 4.5ga6) in conhost"
      rpa_wait_for(function() { s <- read(ctx); if (any(grepl("Sign in", s, fixed = TRUE)) && !locked(ctx)) TRUE else NULL },
                   timeout = 15, label = "the sign-in screen in wc3270")
      message(sprintf("  host pid %d (matches its log); wc3270 pid %d under conhost pid %d", ctx$pid, ctx$emu_pid, ctx$host_pid))
    }
  }

  # ---- warnings: a box drawn over the screen (rows 17-21), answered with Y/N in its reply field
  # and Enter, or Enter alone.
  answer_inpage <- function(ctx) {
    s <- tryCatch(read(ctx), error = function(e) soft(e, NULL))
    if (is.null(s)) return(FALSE)
    hit <- which(startsWith(trimws(s), "| ") & grepl(prompt_re, s))
    if (!length(hit)) return(FALSE)
    text <- trimws(sub("^\\s*\\|\\s*", "", s[hit[1]]))
    text <- trimws(sub("\\|\\s*$", "", text))
    yn <- grepl(yes_no, text)
    ans <- cis_choose(ctx, text, if (yn) c("Yes", "No") else "OK")
    if (yn) put(ctx, "Reply Y (Yes) or N (No)", if (ans == "Yes") "Y" else "N")
    aid(ctx, "Enter()")
    cis_note_dialog(ctx, "prompt", text, ans)
    TRUE
  }

  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]
  tab_key <- c(Summary = 5L, Procedure = 6L, Haemodynamics = 7L, Medications = 8L, Reports = 9L)
  # The record header (row 2) names the open procedure.
  header_has_proc <- function(ctx, s) length(s) >= 2L && grepl(ctx$proc, s[2], fixed = TRUE)

  list(
    access_path = if (backend == "s3270") "tn3270+s3270-pipe+screen-buffer" else "tn3270+wc3270+conhost-textpattern+keys",

    launch = function(ctx, root, direct) {
      o <- ctx$opts
      script <- normalizePath(file.path(root, "tn3270", "cardiosys_3270.py"), winslash = "/")
      a <- c("-I", script, "--port", port, "--chaos", format(o$chaos),
             if (!is.na(o$seed)) c("--seed", o$seed), if (isTRUE(o$fast)) "--fast")
      dir.create(ctx$log_dir, recursive = TRUE, showWarnings = FALSE)
      ctx$launched <- Sys.time()
      ctx$server <- processx::process$new(normalizePath(python, winslash = "/", mustWork = TRUE), a,
                                          stdout = file.path(ctx$out_dir, "host.log"), stderr = "2>&1",
                                          cleanup = TRUE)
    },

    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      ctx$on_fail <- function(ctx, label) evidence(ctx, label, "failed step")
      ev <- NULL
      rpa_wait_for(function() {
        ev <<- cis_events(ctx$kind, ctx$launched)
        if (nrow(ev) && any(ev$event == "start")) TRUE else NULL
      }, timeout = 15, label = "the 3270 host's start event")
      f <- file.path(Sys.getenv("TEMP"), "cardiosys", paste0(ctx$kind, "-events.jsonl"))
      ln <- grep('"event":"start"', readLines(f, warn = FALSE, encoding = "UTF-8"), value = TRUE)
      m <- regmatches(ln[length(ln)], regexec('"pid":"([0-9]+)"', ln[length(ln)]))[[1]]
      logged <- as.integer(m[2])
      ctx$pid <- ctx$server$get_pid()
      if (!identical(as.integer(ctx$pid), logged)) stop(sprintf("the host's PID %d and its log (%d) disagree", ctx$pid, logged), call. = FALSE)
      if (backend == "wc3270") {
        ctx$wc_stops <- list(); ctx$wc_lost <- NULL
        connect(ctx)
      } else {
      ctx$emu <- processx::process$new(normalizePath(file.path(tools_dir, "s3270.exe"), winslash = "/", mustWork = TRUE),
                                       c("-model", "3278-2", "-utf8"), stdin = "|", stdout = "|", stderr = "2>&1",
                                       cleanup = TRUE)
      ctx$emu_buf <- character()
      ctx$emu_version <- tryCatch(system2(file.path(tools_dir, "s3270.exe"), "-v", stdout = TRUE, stderr = TRUE)[1],
                                  error = function(e) "?")
      r <- emu_cmd(ctx, sprintf("Connect(127.0.0.1:%d)", as.integer(port)), timeout = 15)
      if (!r$ok) fail("cis_tn3270_connect_failed", "could not connect to the 3270 host on 127.0.0.1:%d: %s",
                      as.integer(port), paste(r$data, collapse = " "))
      r <- emu_cmd(ctx, "Wait(15,InputField)", 20)
      if (!r$ok) fail("cis_tn3270_no_signin", "no sign-in screen 15 s after connecting")
      message(sprintf("  host pid %d (matches its log); s3270 pid %d, %s", ctx$pid, ctx$emu$get_pid(), ctx$emu_version))
      }
      if (!seen(ctx, "Sign in")) fail("cis_tn3270_no_signin", "the first screen is not the sign-in screen")
      put(ctx, "User ID", "cardio1")
      put(ctx, "Password", cis_password(), secret = TRUE)
      aid(ctx, "Enter()", wait = 30)   # the splash keeps the keyboard locked for 2-6 s
      cis_until(ctx, function() seen(ctx, "Procedure search"), timeout = 40, label = "the search screen after the splash")
    },

    search = function(ctx, proc_no) {
      cis_step(ctx, "search", function() {
        if (!seen(ctx, "Procedure search")) fail("cis_tn3270_wrong_screen", "not on the search screen")
        put(ctx, "Procedure no. . .", proc_no)
        aid(ctx, "Enter()")
      }, function() {
        s <- read(ctx)
        ctx$not_found || (seen(ctx, "1 procedure found", s) && any(grepl(paste0("^\\s+", proc_no, " "), s)))
      })
      !ctx$not_found
    },

    # "O" in the Sel column beside the result, then Enter (PF4 does the same).
    open = function(ctx) {
      cis_step(ctx, "open", function() {
        put(ctx, "Sel Procedure no.", "O")
        aid(ctx, "Enter()")
      }, function() { s <- read(ctx); seen(ctx, "Patient record", s) && header_has_proc(ctx, s) })
    },

    tab = function(ctx, t) {
      cis_step(ctx, paste("tab", t), function() {
        aid(ctx, sprintf("PF(%d)", tab_key[[t]]))
      }, function() { s <- read(ctx); seen(ctx, paste("----", t, "----"), s) && header_has_proc(ctx, s) }, timeout = 6)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() aid(ctx, "PF(10)"),
               function() { s <- read(ctx); seen(ctx, "Save report as", s) && seen(ctx, "File name:", s) }, timeout = 8)
    },

    save_as = function(ctx, target) {
      target <- normalizePath(target, winslash = "\\", mustWork = FALSE)
      before <- if (file.exists(target)) file.mtime(target) else as.POSIXct(0, origin = "1970-01-01")
      cis_step(ctx, "save", function() {
        if (!seen(ctx, "Save report as")) fail("cis_tn3270_wrong_screen", "Save report as is not on screen")
        put(ctx, "File name:", target)
        aid(ctx, "Enter()")
      }, function() {
        # The logged path must be the typed one exactly.
        file.exists(target) && file.mtime(target) > before && seen(ctx, paste("Saved", basename(target))) &&
          !seen(ctx, "File name:") && identical(saved_path(ctx), target)
      }, timeout = 10)
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        if (seen(ctx, "Save report as")) aid(ctx, "PF(12)")   # a Save As left open by a failed step
        aid(ctx, "PF(3)")
      }, function() { s <- read(ctx); seen(ctx, "Procedure search", s) && !seen(ctx, "Patient record", s) })
    },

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
        cis_until(ctx, function() { s <- read(ctx); all(vapply(want, function(v) seen(ctx, v, s), TRUE)) },
                  timeout = 3, label = paste("the record's values after", step))
        TRUE
      }, error = function(e) soft(e, FALSE))
      ctx$verified <- (ctx$verified %||% 0L) + 1L
      if (!ok) {
        miss <- want[!vapply(want, function(v) seen(ctx, v, ctx$scr), TRUE)]
        f <- evidence(ctx, paste("verify", step), paste("not on screen:", paste(miss, collapse = "; ")))
        stop(sprintf("read-back after %s: not on screen: %s (screen saved to %s)", step,
                     paste(miss, collapse = "; "), basename(f)), call. = FALSE)
      }
      invisible(TRUE)
    },

    quit = function(ctx) {
      if (!is.null(ctx$emu) && ctx$emu$is_alive()) {
        try(emu_cmd(ctx, "Disconnect()", 5), silent = TRUE)
        try(emu_cmd(ctx, "Quit()", 5), silent = TRUE)
      }
    },

    close = function(ctx) {
      if (!is.null(ctx$emu) && ctx$emu$is_alive()) ctx$emu$kill()
      # wc3270: closing the console window ends it; its own PID is stopped only if it is still there.
      if (!is.null(ctx$main)) try(rpa_window_close(ctx$main), silent = TRUE)
      if (!is.null(ctx$emu_pid)) {
        alive <- function() ctx$emu_pid %in% rpa_processes()$pid
        tryCatch(rpa_wait_for(function() if (!alive()) TRUE else NULL, timeout = 3, label = "wc3270 to exit"),
                 error = function(e) if (alive()) tools::pskill(ctx$emu_pid))
      }
      if (!is.null(ctx$server) && ctx$server$is_alive()) ctx$server$kill()
    },

    report = function(ctx) {
      cat(sprintf("  3270: host pid %s, %s; %d screen reads, %d field read-backs, %d record read-backs\n",
                  ctx$pid, ctx$emu_version %||% "?", ctx$reads %||% 0L, ctx$readbacks %||% 0L, ctx$verified %||% 0L))
    }
  )
}
