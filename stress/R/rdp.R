# CardioSys through Remote Desktop: the Electron (Linux build) and Tkinter builds run inside an
# xrdp session in the WSL Ubuntu distro, and the runner drives them through mstsc on the Windows
# desktop (stress/rdp/README.md has the setup). Everything the robot can reach is the mstsc
# window: UI Automation sees one TscShellContainerClass window with no elements for the remote
# app, and no app process exists on Windows. So:
#   - X-pass: a selector search under the mstsc window must stop within 5 s with winrpa's classed
#     "remote session: pixels only" error (winrpa_remote_session), never a chain of timeouts.
#     login() probes it with rpa_wait_find() and rpa_find() and records how fast it stopped.
#   - F-pass: then the app is driven from pixels. Text is read with OCR of the mstsc window,
#     clicks go to screen points inside it, keys go to it as scan codes (mstsc forwards key
#     events by scan code). Each typed value is read back through the session clipboard
#     (xrdp redirects it) where that works, else by OCR; each step's result is checked by OCR,
#     and the record's values on screen are checked against data/procedures.csv (ad$verify).
#   - Disturbances: mstsc is minimised in the middle of a step on some rows (a minimised RDP
#     window stops drawing, so OCR sees nothing until it is restored), and on others it is shrunk
#     to its restored size before the search (the session is then clipped behind scroll bars and
#     the window must be maximised again). The session's own resolution cannot change under a
#     running app here: xrdp's output has one mode, and mstsc started from the command line sends
#     no dynamic resize (see too_small() below).
#   - A dropped session shows as mstsc's own dialog (#32770 "Remote Desktop Connection"), which
#     the runner's dialog guard refuses to answer, so the run stops and names it.

rdp_adapter <- function(root, app = c("electron", "tk")) {
  app <- match.arg(app)
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")
  distro <- getOption("cis.wsl_distro", "Ubuntu")
  user <- getOption("cis.wsl_user", NULL)   # NULL: the distro's default user, who logs in to xrdp
  host <- getOption("cis.rdp_host", "localhost:3390")
  key <- function(keys) rpa_key_chord(keys, use_scancode = TRUE)

  # ---- WSL side ----------------------------------------------------------------------------
  wsl_path <- function(p) {
    p <- normalizePath(p, winslash = "/", mustWork = FALSE)
    sub("^([A-Za-z]):", "/mnt/\\L\\1", p, perl = TRUE)
  }
  wsl <- function(args, root_user = FALSE, timeout = 60) {
    u <- if (root_user) c("-u", "root") else if (!is.null(user)) c("-u", user)
    # system2 joins its arguments with spaces and quotes none of them on Windows.
    q <- ifelse(grepl("[[:space:]|()$&<>]", args), shQuote(args, type = "cmd"), args)
    out <- suppressWarnings(system2("wsl.exe", c("-d", distro, u, "-e", q), stdout = TRUE, stderr = TRUE,
                                    stdin = "NUL", timeout = timeout))
    status <- attr(out, "status") %||% 0L
    out <- gsub("\r", "", out, fixed = TRUE)
    attr(out, "status") <- status
    out
  }
  rdp_dir <- wsl_path(file.path(root, "rdp"))
  app_sh <- function(...) wsl(c("sh", paste0(rdp_dir, "/app.sh"), ...))
  session_display <- function() {
    d <- app_sh("display")
    d <- d[grepl("^:[0-9]+$", d)]
    if (length(d)) d[1] else NA_character_
  }
  session_size <- function() {
    s <- app_sh("screen")
    s <- s[grepl("^[0-9]+ [0-9]+$", s)]
    if (length(s)) s[1] else NA_character_
  }

  # ---- the mstsc window ----------------------------------------------------------------------
  client_window <- function() {
    w <- rpa_windows()
    w <- w[w$class_name == "TscShellContainerClass" & startsWith(w$name, host), , drop = FALSE]
    if (!nrow(w)) return(NULL)
    tryCatch(rpa_window(sprintf("^%s", gsub(".", "\\.", host, fixed = TRUE)), class_name = "TscShellContainerClass",
                        pid = w$pid[1], regex = TRUE), error = function(e) NULL)
  }
  minimised <- function(ctx) {
    i <- tryCatch(info(ctx$main), error = function(e) NULL)
    is.null(i) || i$left <= -30000 || i$right <= i$left
  }
  # The session is drawn 1:1 in the mstsc window, so the window must be big enough to show all
  # of it: maximised, mstsc grows to the session's size (1440x900 plus its frame) and no more.
  # Smaller, it shows scroll bars and clips the session; minimised, it stops drawing altogether.
  # mstsc does not resize the session to its window here (xrdp's output has one mode, and mstsc
  # started without an .rdp file sends no dynamic resize), so a resolution change would need a
  # reconnect, and with it the user's password.
  too_small <- function(ctx) {
    i <- info(ctx$main)
    sz <- as.integer(strsplit(ctx$session %||% "0 0", " ")[[1]])
    (i$right - i$left) < sz[1] + 10 || (i$bottom - i$top) < sz[2] + 30
  }
  ensure_shown <- function(ctx) {
    mini <- minimised(ctx)
    if (!mini && !too_small(ctx)) return(invisible(FALSE))
    t0 <- Sys.time()
    if (mini) {
      rpa_window_restore(ctx$main)
      rpa_wait_for(function() if (!minimised(ctx)) TRUE else NULL, timeout = 10, interval = 0.1,
                   label = "mstsc window restored")
    }
    if (too_small(ctx)) {
      rpa_window_maximize(ctx$main)
      rpa_wait_for(function() if (!too_small(ctx)) TRUE else NULL, timeout = 10, interval = 0.1,
                   label = "mstsc window big enough for the session")
    }
    rpa_window_focus(ctx$main)
    Sys.sleep(0.3)   # the client repaints the whole session after a restore
    ctx$ocr_t <- NULL
    for (d in c("pending_min", "pending_shrink")) {
      if (!is.null(ctx[[d]]) && is.null(ctx[[d]]$healed_s)) ctx[[d]]$healed_s <- round(secs(t0), 2)
    }
    invisible(TRUE)
  }

  # ---- OCR helpers (as in dearpygui.R) -------------------------------------------------------
  screen <- function(ctx, max_age = 0.3) {
    if (!is.null(ctx$ocr_t) && secs(ctx$ocr_t) < max_age) return(ctx$ocr)
    ensure_shown(ctx)
    t0 <- Sys.time()
    ctx$ocr <- rpa_ocr(ctx$main, scale = 2)
    ctx$ocr_t <- Sys.time()
    ctx$ocr_ms <- c(ctx$ocr_ms, 1000 * secs(t0))
    ctx$ocr
  }
  forget <- function(ctx) ctx$ocr_t <- NULL
  find <- function(ctx, text, regex = FALSE, max_age = 0.3) {
    m <- rpa_find_text(text, regex = regex, all = TRUE, words = screen(ctx, max_age))
    m[order(m$y, m$x), , drop = FALSE]
  }
  seen <- function(ctx, text, regex = FALSE) nrow(find(ctx, text, regex)) > 0L
  wait_word <- function(ctx, text, regex = FALSE, timeout = 6) {
    m <- NULL
    rpa_wait_for(function() {
      m <<- find(ctx, text, regex, max_age = 0)
      if (nrow(m)) TRUE else NULL
    }, timeout = timeout, interval = 0.05, label = sprintf("'%s' on screen", text))
    m
  }
  # Click a screen point, which must be inside the shown mstsc window: the input goes to the
  # remote session there and nowhere else.
  click_at <- function(ctx, x, y, clicks = 1L) {
    ensure_shown(ctx)
    r <- info(ctx$main)
    if (x < r$left + 8 || x > r$right - 8 || y < r$top + 30 || y > r$bottom - 8) {
      stop(sprintf("click point (%.0f, %.0f) is outside the Remote Desktop window", x, y), call. = FALSE)
    }
    rpa_mouse_move(x, y)
    Sys.sleep(0.05)
    rpa_mouse_click(x, y, clicks = clicks)
    forget(ctx)
  }
  click_word <- function(ctx, text, regex = FALSE, pick = 1L, timeout = 6) {
    m <- wait_word(ctx, text, regex, timeout)
    m <- m[if (identical(pick, "right")) which.max(m$x) else pick, ]
    click_at(ctx, m$center_x, m$center_y)
    invisible(m)
  }

  # Replace an input's text by keystrokes, and (unless secret) read it back. End, Shift+Home,
  # Delete clears a field in every toolkit here (Ctrl+A in a Tk entry on X11 is "line start").
  clear_field <- function() {
    key("end"); key(c("shift", "home")); key("delete")
  }
  type_text <- function(ctx, text, secret = FALSE) {
    rpa_type(ctx$main, text, mode = "scancode", delay_ms = 15L, secret = secret)
  }
  read_field <- function(ctx) {
    if (!isTRUE(ctx$clip_ok)) return(NA_character_)
    got <- rpa_with_clipboard({
      rpa_clipboard_set("")
      key("end"); key(c("shift", "home")); key(c("ctrl", "c"))
      tryCatch(rpa_wait_for(function() { v <- rpa_clipboard_get(); if (nzchar(v)) v else NULL },
                            timeout = 2, interval = 0.05, label = "copied text"),
               error = function(e) "")
    })
    key("end")
    got
  }
  # OCR read-back of typed text. OCR confuses 1/l/I/| and 0/O in an entry's font, so both sides
  # are folded the same way. A long value (a file path) scrolls inside its entry: then the
  # visible part, at least 16 characters of it, must be a piece of the typed value.
  ocr_fold <- function(x) gsub("O", "0", chartr("ILl|", "1111", toupper(gsub("\\s+", "", x))))
  typed_seen <- function(ctx, text) {
    t <- ocr_fold(text)
    w <- vapply(screen(ctx, max_age = 0)$text, ocr_fold, "")
    any(w == t) || any(nchar(w) >= min(nchar(t), 16L) & vapply(w, grepl, NA, x = t, fixed = TRUE))
  }
  fill_here <- function(ctx, text, secret = FALSE, label = "field") {
    clear_field()
    type_text(ctx, text, secret)
    forget(ctx)
    if (secret) return(invisible(TRUE))
    got <- read_field(ctx)
    if (is.na(got) || !nzchar(got)) {
      # No session clipboard, or the copy brought nothing back (xrdp's clipboard channel stops
      # answering at times): the typed text must show on screen. A copy that brings back other
      # text is a wrong value and fails below.
      if (!is.na(got)) {
        # Stop asking a clipboard that does not answer (2 s per field); say where it stopped.
        ctx$clip_miss <- (ctx$clip_miss %||% 0L) + 1L
        ctx$clip_ok <- FALSE
        ctx$clip_lost <- sprintf("%s row %d", ctx$proc %||% "sign-in", ctx$row_i %||% 0L)
        cat(sprintf("    session clipboard stopped answering (%s); OCR read-back from here\n", ctx$clip_lost))
      }
      cis_until(ctx, function() typed_seen(ctx, text), timeout = 3, label = sprintf("typed '%s' on screen", text))
    } else if (!identical(got, text)) {
      stop(sprintf("typed '%s' into the %s but it reads back '%s'", text, label, got), call. = FALSE)
    }
    invisible(TRUE)
  }
  fill <- function(ctx, x, y, text, secret = FALSE, label = "field") {
    click_at(ctx, x, y)
    Sys.sleep(0.08)
    fill_here(ctx, text, secret, label)
  }

  # ---- prompts drawn in the session (in-page modals, GTK message boxes, Tk message boxes) ---
  prompts <- c("No procedure found", "Record not filled", "Unsigned report", "Session will expire",
               "Invalid user", "already exists")
  yes_no <- "Record not filled|Unsigned report|already exists"
  answer_inpage <- function(ctx) {
    w <- screen(ctx, max_age = 0)
    m <- NULL
    for (p in prompts) {
      m <- rpa_find_text(p, words = w)
      if (nrow(m)) break
    }
    if (!nrow(m)) return(FALSE)
    m <- m[1L, ]
    # The prompt's text: its line and the next two (a long file name wraps).
    lines <- w[w$y >= m$y - 30 & w$y < m$y + 50 & abs(w$center_x - m$center_x) < 450, , drop = FALSE]
    top <- tapply(lines$y, lines$line, min)
    text <- paste(vapply(split(lines$text, lines$line)[order(top)], paste, "", collapse = " "), collapse = " ")
    # From the prompt's phrase on: the dialog title and the icon (OCR reads it as "o") come
    # before it, and cis_choose() matches the phrase at the start ("^No procedure found").
    # Not for "<file> already exists": the file name before it is checked below.
    at <- regexpr(p, text, fixed = TRUE)
    if (at > 0 && p != "already exists") text <- substring(text, at)
    if (p == "already exists" && !grepl("cath", text, ignore.case = TRUE)) {
      stop(sprintf("A prompt in the remote session asks to replace a file that is not the runner's report: '%s'",
                   substr(text, 1, 160)), call. = FALSE)
    }
    buttons <- if (grepl(yes_no, text, ignore.case = TRUE)) c("Yes", "No") else "OK"
    ans <- cis_choose(ctx, text, buttons)
    pat <- if (ans == "OK") "^[O0]K$" else sprintf("^%s$", ans)
    btn <- rpa_find_text(pat, regex = TRUE, all = TRUE, words = w)
    btn <- btn[btn$y > m$y & btn$y < m$y + 220 & abs(btn$center_x - m$center_x) < 450, , drop = FALSE]
    if (!nrow(btn)) return(FALSE)   # still drawing; next poll
    btn <- btn[order(btn$y), , drop = FALSE]
    click_at(ctx, btn$center_x[1], btn$center_y[1])
    cis_note_dialog(ctx, "in-session", text, ans)
    tryCatch(rpa_wait_for(function() {
      g <- rpa_find_text(m$text, words = screen(ctx, max_age = 0))
      if (!nrow(g) || abs(g$y[1] - m$y) > 4 || abs(g$x[1] - m$x) > 4) TRUE else NULL
    }, timeout = 3, interval = 0.05, label = "prompt to close"), error = function(e) NULL)
    TRUE
  }

  # ---- disturbances --------------------------------------------------------------------------
  note_disturbance <- function(ctx, kind, ...) {
    ctx$disturb[[length(ctx$disturb) + 1L]] <- data.frame(proc_no = ctx$proc, row = ctx$row_i, kind = kind, ...,
                                                          stringsAsFactors = FALSE)
  }
  every <- as.integer(getOption("cis.rdp_disturb_every", 6L))   # 0: no disturbances
  # Before a search, on some rows: shrink mstsc back to its normal (restored) size, 800x600 or
  # whatever it was, which clips the session behind scroll bars. The first screen read finds the
  # window too small and maximises it again.
  shrink_if_due <- function(ctx) {
    if (every <= 0L || ctx$row_i %% every != 0L) return(invisible())
    ctx$pending_shrink <- new.env()
    ctx$pending_shrink$t0 <- Sys.time()
    rpa_window_restore(ctx$main)
    rpa_wait_for(function() if (too_small(ctx)) TRUE else NULL, timeout = 5, interval = 0.05, label = "mstsc shrunk")
    i <- info(ctx$main)
    ctx$pending_shrink$size <- sprintf("%dx%d", i$right - i$left, i$bottom - i$top)
    forget(ctx)
  }
  finish_shrink <- function(ctx) {
    ps <- ctx$pending_shrink
    if (is.null(ps)) return(invisible())
    ctx$pending_shrink <- NULL
    note_disturbance(ctx, sprintf("shrink window to %s", ps$size), healed_s = ps$healed_s %||% NA,
                     seconds = round(secs(ps$t0), 2))
  }
  # In the middle of a step: minimise mstsc right after the click. The step's check then finds
  # the window minimised, restores it and waits for the session to paint.
  minimise_if_due <- function(ctx) {
    if (every <= 0L || ctx$row_i %% every != 3L) return(invisible())
    ctx$pending_min <- new.env()
    ctx$pending_min$t0 <- Sys.time()
    rpa_window_minimize(ctx$main)
    rpa_wait_for(function() if (minimised(ctx)) TRUE else NULL, timeout = 5, interval = 0.05, label = "mstsc minimised")
    forget(ctx)
  }
  finish_minimise <- function(ctx) {
    pm <- ctx$pending_min
    if (is.null(pm)) return(invisible())
    ctx$pending_min <- NULL
    note_disturbance(ctx, "minimise mid-step", healed_s = pm$healed_s %||% NA, seconds = round(secs(pm$t0), 2))
  }

  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]
  # OCR reads a selected tab with its frame, e.g. "(Haemodynamic", and runs words that share a
  # baseline into one line ("File Actions"), so the patterns below match a word inside a line:
  # not ^...$ (rpa_find_text() matches a regex per line).
  word_re <- function(w, stem = FALSE) {
    sprintf("(?<![A-Za-z])%s%s", if (stem) substr(w, 1, nchar(w) - 1L) else w, if (stem) "" else "(?![A-Za-z])")
  }
  # The tab row: where at least two tab names line up. The selected tab can be unreadable
  # (Electron draws it white on blue), so no single name marks the row.
  tab_names <- c("Summary", "Procedure", "Haemodynamics", "Medications", "Reports")
  tab_row <- function(ctx, max_age = 0.3) {
    m <- do.call(rbind, lapply(tab_names, function(t) {
      f <- find(ctx, word_re(t, stem = TRUE), regex = TRUE, max_age = max_age)
      if (nrow(f)) data.frame(tab = t, y = f$center_y) else NULL
    }))
    if (is.null(m)) return(NA_real_)
    for (y in sort(unique(m$y))) {
      if (length(unique(m$tab[abs(m$y - y) < 8])) >= 2L) return(y)
    }
    NA_real_
  }
  tab_row_y <- function(ctx) {
    y <- NA_real_
    rpa_wait_for(function() { y <<- tab_row(ctx, max_age = 0); if (!is.na(y)) TRUE else NULL },
                 timeout = 6, interval = 0.05, label = "the record's tab row")
    y
  }
  home_proof <- if (app == "electron") "Procedure no." else "Procedure search"

  list(
    access_path = "remote:ocr+keys",

    launch = function(ctx, root, direct) {
      ctx$disturb <- list()
      ctx$row_i <- 0L
      out <- wsl(c("sh", paste0(rdp_dir, "/prepare.sh")), root_user = TRUE)
      cat(paste0("  ", out, "\n"), sep = "")
      # The distro stops a few seconds after its last wsl.exe client exits, and the xrdp session
      # (and the logged-in desktop) with it. Keep one client attached; it is left running for
      # later runs, so the session survives between them (stress/rdp/README.md).
      if (!length(wsl(c("pgrep", "-f", "^sleep (86399|infinity)$")))) {
        system2("wsl.exe", c("-d", distro, if (!is.null(user)) c("-u", user), "-e", "sleep", "86399"),
                wait = FALSE, stdout = FALSE, stderr = FALSE)
      }
      main <- client_window()
      if (is.null(main)) {
        system2("mstsc.exe", c(paste0("/v:", host), "/w:1440", "/h:900"), wait = FALSE)
        cat(sprintf("  started mstsc /v:%s: accept the certificate prompt and log in to xrdp\n", host))
      }
      wait <- as.numeric(getOption("cis.rdp_login_wait", 600))
      rpa_wait_for(function() if (!is.na(session_display()) && !is.null(client_window())) TRUE else NULL,
                   timeout = wait, interval = 2, label = "an xrdp session logged in through mstsc")
      ctx$main <- client_window()
      ctx$pid <- info(ctx$main)$pid
      ctx$display <- session_display()
      ctx$session <- session_size()
      # The app logs to /tmp/cardiosys in the distro; read it over \\wsl.localhost.
      unc <- sprintf("\\\\wsl.localhost\\%s\\tmp\\cardiosys\\%s-events.jsonl", distro, app)
      do.call(options, stats::setNames(list(unc), paste0("cis.events_file.", ctx$kind)))
      # The event-log cross-check compares the app's timestamps with the runner's clock.
      skew <- as.numeric(wsl(c("date", "+%s.%N"))[1]) - as.numeric(Sys.time())
      ctx$clock_skew <- skew
      if (is.na(skew) || abs(skew) > 1.5) {
        stop(sprintf("the WSL clock is %.1f s off the Windows clock; the event-log cross-check needs them within 1.5 s (wsl --shutdown resyncs it)", skew), call. = FALSE)
      }
      o <- ctx$opts
      a <- c("--chaos", format(o$chaos), if (!is.na(o$seed)) c("--seed", o$seed), if (isTRUE(o$fast)) "--fast")
      started <- app_sh("start", app, a)
      cat(paste0("  ", started, "\n"), sep = "")
      if (!any(grepl("^pid [0-9]+ display", started))) stop("the app did not start in the xrdp session: ", paste(started, collapse = " "), call. = FALSE)
      ctx$wsl_pid <- as.integer(sub("^pid ([0-9]+).*", "\\1", grep("^pid", started, value = TRUE)[1]))
      cat(sprintf("  mstsc pid %d, session %s (%s), clock skew %.2f s\n", ctx$pid, ctx$display, ctx$session, skew))
    },

    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      ctx$on_fail <- function(ctx, label) cis_evidence(ctx, label, screen(ctx, max_age = 0))
      rpa_window_focus(ctx$main)
      # X-pass: what a selector-based script meets first. It must stop at once, classed.
      probe <- function(f) {
        t0 <- Sys.time()
        e <- tryCatch({ f(); NULL }, error = function(e) e)
        list(seconds = round(secs(t0), 2), class = if (is.null(e)) "none" else class(e)[1],
             remote = inherits(e, "winrpa_remote_session"), message = if (is.null(e)) "" else conditionMessage(e))
      }
      ctx$xpass <- list(
        wait_find = probe(function() rpa_wait_find(ctx$main, name = "User ID", timeout = 30)),
        find = probe(function() rpa_find(ctx$main, name = "Log in", control_type = "Button"))
      )
      ctx$xpass_client <- rpa_remote_client(ctx$main)
      for (p in names(ctx$xpass)) {
        x <- ctx$xpass[[p]]
        cat(sprintf("  X-pass %s: %s after %.2f s%s\n", p, x$class, x$seconds,
                    if (nzchar(x$message)) paste0(" - ", substr(gsub("\\s+", " ", x$message), 1, 110)) else ""))
        if (!x$remote || x$seconds >= 5) stop(sprintf("X-pass failed: %s did not stop with winrpa_remote_session within 5 s", p), call. = FALSE)
      }
      # F-pass from here on. The sign-in inputs sit under their labels.
      u <- wait_word(ctx, "User ID", timeout = 40)[1L, ]
      below <- if (app == "electron") 20 else 16
      click_at(ctx, u$x + 60, u$y + u$height + below)
      Sys.sleep(0.1)
      # Is the session clipboard there? Type the user ID and try to copy it back.
      clear_field()
      type_text(ctx, "cardio1")
      ctx$clip_ok <- TRUE
      got <- read_field(ctx)
      ctx$clip_ok <- identical(got, "cardio1")
      cat(sprintf("  session clipboard read-back: %s\n", if (ctx$clip_ok) "works" else sprintf("no (read '%s'); OCR read-back instead", got)))
      if (!ctx$clip_ok) cis_until(ctx, function() typed_seen(ctx, "cardio1"), timeout = 3, label = "typed user ID on screen")
      p <- wait_word(ctx, "Password")[1L, ]
      fill(ctx, p$x + 60, p$y + p$height + below, cis_password(), secret = TRUE)
      click_word(ctx, "^Log in$", regex = TRUE)
      cis_until(ctx, function() seen(ctx, home_proof) && seen(ctx, "^Search$", regex = TRUE),
                timeout = 40, label = "CardioSys home after sign-in")
    },

    search = function(ctx, proc_no) {
      ctx$row_i <- ctx$row_i + 1L
      shrink_if_due(ctx)
      cis_step(ctx, "search", function() {
        lab <- wait_word(ctx, "Procedure no.")[1L, ]   # top-most: the label, not the table heading
        fill(ctx, lab$x + lab$width + 60, lab$center_y, proc_no, label = "procedure box")
        key("enter")
        forget(ctx)
      }, function() {
        ok <- ctx$not_found ||
          (if (app == "electron") nrow(find(ctx, proc_no)) >= 2L else seen(ctx, "procedure found"))
        if (ok) finish_shrink(ctx)
        ok
      }, timeout = 10)
      !ctx$not_found
    },

    open = function(ctx) {
      cis_step(ctx, "open", function() {
        lab <- wait_word(ctx, "Procedure no.")[1L, ]
        # The result row: the procedure number below the search box.
        m <- find(ctx, ctx$proc, max_age = 0)
        m <- m[m$y > lab$y + 20, , drop = FALSE]
        if (!nrow(m)) stop("the result row is not on screen", call. = FALSE)
        click_at(ctx, m$center_x[1], m$center_y[1])
        Sys.sleep(0.15)
        click_word(ctx, "^Open$", regex = TRUE)
      }, function() !is.na(tab_row(ctx)), timeout = 10)
    },

    tab = function(ctx, t) {
      proof <- switch(t,
        Procedure = "Access site", Haemodynamics = "Cardiac output",
        Medications = if (app == "electron") "Allergy status" else "(?<!\\S)Medication(?!s)",
        Reports = if (app == "electron") "Export PDF" else "Documents")
      cis_step(ctx, paste("tab", t), function() {
        y <- tab_row_y(ctx)
        m <- find(ctx, word_re(t, stem = TRUE), regex = TRUE)
        m <- m[abs(m$center_y - y) < 8, , drop = FALSE]
        if (!nrow(m)) stop(sprintf("tab '%s' not read on the tab row", t), call. = FALSE)
        click_at(ctx, m$center_x[1], m$center_y[1])
        if (t == "Haemodynamics") minimise_if_due(ctx)
      }, function() {
        ok <- seen(ctx, proof, regex = startsWith(proof, "("))
        if (ok) finish_minimise(ctx)
        ok
      }, timeout = 10)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        if (app == "electron") {
          click_word(ctx, "Export PDF")
        } else {
          a <- click_word(ctx, word_re("Actions"), regex = TRUE)
          # Wait for the item in the drop-down: the Reports tab also shows "Use Actions > Export
          # PDF..." further down, which is not the menu.
          in_menu <- function() {
            m <- find(ctx, "Export PDF", max_age = 0)
            m[m$y > a$y & m$y < a$y + 90 & abs(m$x - a$x) < 160, , drop = FALSE]
          }
          m <- NULL
          tryCatch(rpa_wait_for(function() { m <<- in_menu(); if (nrow(m)) TRUE else NULL },
                                timeout = 4, interval = 0.05, label = "Actions menu"), error = function(e) NULL)
          if (is.null(m) || !nrow(m)) {
            # Evidence of the open (or unopened) menu: the step's own dump comes after Escape.
            try(rpa_screenshot(ctx$main, path = file.path(ctx$out_dir, "steps",
                sprintf("%s_actions_menu_%s.bmp", ctx$proc, format(Sys.time(), "%H%M%OS2")))), silent = TRUE)
            key("escape")
            stop("'Export PDF...' not read in the Actions menu", call. = FALSE) }
          click_at(ctx, m$center_x[1], m$center_y[1])
        }
      }, function() seen(ctx, "Save report as") && seen(ctx, if (app == "electron") "^Name" else "File name", regex = app == "electron"),
      timeout = 10)
    },

    save_as = function(ctx, path) {
      cis_until(ctx, function() seen(ctx, "Save report as"), timeout = 15, label = "Save As dialog")
      started <- Sys.time()
      target <- wsl_path(path)
      if (app == "tk") {
        # Tk's own file dialog on X11: the "File name:" entry is to the right of its label.
        lab <- wait_word(ctx, "File name")[1L, ]
        fill(ctx, lab$x + lab$width + 80, lab$center_y, target, label = "file name box")
      } else {
        # GTK's Save dialog opens with the Name box focused.
        fill_here(ctx, target, label = "Name box")
      }
      key("enter")
      forget(ctx)
      cis_until(ctx, function() {
        file.exists(path) && file.mtime(path) >= started - 2 && !seen(ctx, "Save report as")
      }, timeout = 20, label = "PDF on disk")
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        # After a failed row: close a Save dialog or menu the row left open in the session.
        if (seen(ctx, "Save report as") || (app == "tk" && seen(ctx, "Export PDF"))) {
          key("escape")
          forget(ctx)
          tryCatch(cis_until(ctx, function() !seen(ctx, "Save report as"), timeout = 3, label = "Save dialog closed"),
                   error = function(e) NULL)
        }
        if (app == "electron") {
          # Right-most "Home": the record banner's button (xfdesktop's Home icon is at the left).
          click_word(ctx, "Home", pick = "right")
        } else {
          # Tk's icon-only Home button: first on the tool bar, under the File menu.
          f <- wait_word(ctx, word_re("File"), regex = TRUE)[1L, ]
          click_at(ctx, f$x + 12, f$y + f$height + 24)
        }
      }, function() seen(ctx, home_proof) && is.na(tab_row(ctx)), timeout = 8)
    },

    verify = function(ctx, step) {
      labels <- if (app == "electron") switch(step,
        open = c("Patient", "MRN", "Date of birth", "Sex", "Attending"),
        `tab Procedure` = c("Procedure", "Date", "Operator", "Contrast volume", "Access site", "Fluoroscopy time"),
        `tab Haemodynamics` = c("LVEF", "Aortic pressure", "LVEDP", "Cardiac output"),
        `tab Medications` = "Allergy status",
        `tab Reports` = c("Document", "Status", "Catheterisation report", "Export PDF"),
        NULL) else switch(step,
        open = c("Patient", "MRN", "Date of birth", "Sex", "Report"),
        `tab Procedure` = c("Procedure", "Date", "Cardiologist", "Access site"),
        `tab Haemodynamics` = c("LVEF", "Aortic pressure", "LVEDP", "Cardiac output", "Fluoroscopy time", "Contrast volume"),
        `tab Medications` = "Medication",
        `tab Reports` = c("Documents", "Consent form"),
        NULL)
      ocr_verify(ctx, step, record(ctx), labels, seen, screen, forget)
    },

    quit = function(ctx) {
      out <- app_sh("stop", app)
      if (length(out)) cat(paste0("  ", out, "\n"), sep = "")
      # Leave mstsc and the xrdp session up for the next run (a new one needs a password).
      ctx$pid <- NA_integer_
    },

    report = function(ctx) {
      cat(sprintf("  session clipboard: %s\n", if (isTRUE(ctx$clip_ok)) "worked all run" else
                  if (!is.null(ctx$clip_lost)) sprintf("stopped answering at %s; OCR read-back after that", ctx$clip_lost) else
                  "not working at sign-in; OCR read-back all run"))
      d <- if (length(ctx$disturb)) do.call(rbind, ctx$disturb) else data.frame()
      if (nrow(d)) {
        utils::write.csv(d, file.path(ctx$out_dir, "disturbances.csv"), row.names = FALSE)
        cat("  disturbances:\n")
        print(d, row.names = FALSE)
      }
      if (!is.null(ctx$xpass)) {
        x <- do.call(rbind, lapply(names(ctx$xpass), function(p) data.frame(probe = p, ctx$xpass[[p]][c("seconds", "class", "remote")])))
        utils::write.csv(x, file.path(ctx$out_dir, "xpass.csv"), row.names = FALSE)
      }
    }
  )
}
