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
#
# Task 28 runs the same app and the same pixel code through three VNC clients instead of mstsc
# (client = ...; stress/vnc/README.md has the setup). The session is a TigerVNC X server in the
# distro, 127.0.0.1:5901, password-protected:
#   - "vncviewer": the TigerVNC viewer on Windows. As with mstsc, a selector search under its
#     window must stop within 5 s with winrpa_remote_session (the X-pass), then pixels.
#   - "novnc": noVNC + websockify (127.0.0.1:6080) in Chrome, and
#   - "guac": Apache Guacamole 1.6.0 (guacd + web app in Docker, 127.0.0.1:8080) in Chrome.
#     Here the robot meets a web page: CDP signs in to the web client (its own HTML form) and
#     proves the session is one <canvas> with none of the app's text in the DOM; UI Automation
#     sees Chrome's document and nothing of the app. winrpa does not know such a page is a
#     remote session, so a selector search there waits out its timeout; the run records that
#     and does not count it as an X-pass. Everything after sign-in is OCR of Chrome's page area,
#     clicks, and scan-code keys, as for mstsc.

rdp_adapter <- function(root, app = c("electron", "tk"), client = c("mstsc", "vncviewer", "novnc", "guac")) {
  app <- match.arg(app)
  client <- match.arg(client)
  browser <- client %in% c("novnc", "guac")
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")
  distro <- getOption("cis.wsl_distro", "Ubuntu")
  user <- getOption("cis.wsl_user", NULL)   # NULL: the distro's default user, who logs in to xrdp
  host <- getOption("cis.rdp_host", "localhost:3390")
  # VNC: the password file and Guacamole's files are made in this folder (never in the repo).
  vnc_dir <- Sys.getenv("CIS_VNC_DIR", file.path(Sys.getenv("TEMP"), "cardiosys", "vnc"))
  vnc_url <- switch(client,
    novnc = "http://127.0.0.1:6080/vnc.html?autoconnect=1&resize=off&reconnect=0",
    guac = "http://127.0.0.1:8080/guacamole/", NA_character_)
  key <- function(keys) rpa_key_chord(keys, use_scancode = TRUE)
  client_label <- switch(client, mstsc = "Remote Desktop", vncviewer = "TigerVNC viewer",
                         novnc = "noVNC page", guac = "Guacamole page")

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
  vnc_sh_path <- paste0(wsl_path(file.path(root, "vnc")), "/vnc.sh")
  vnc_user <- NULL   # the distro user who runs the VNC session (root starts Docker for them)
  vnc_sh <- function(..., root_user = FALSE, timeout = 60) {
    env <- c("env", paste0("CIS_VNC_DIR=", wsl_path(vnc_dir)), if (root_user) paste0("CIS_VNC_USER=", vnc_user))
    wsl(c(env, "sh", vnc_sh_path, ...), root_user = root_user, timeout = timeout)
  }
  app_sh <- function(act, ...) {
    if (client == "mstsc") wsl(c("sh", paste0(rdp_dir, "/app.sh"), act, ...))
    else if (act %in% c("start", "stop")) vnc_sh("app", act, ...)
    else vnc_sh(act, ...)
  }
  session_display <- function() {
    if (client != "mstsc") return(":5")   # vnc.sh's X server
    d <- app_sh("display")
    d <- d[grepl("^:[0-9]+$", d)]
    if (length(d)) d[1] else NA_character_
  }
  session_size <- function() {
    s <- app_sh("screen")
    s <- s[grepl("^[0-9]+ [0-9]+$", s)]
    if (length(s)) s[1] else NA_character_
  }

  # ---- the client window (mstsc, the TigerVNC viewer, or Chrome) ------------------------------
  client_window <- function(ctx = NULL) {
    if (browser) return(ctx$main)
    if (client == "vncviewer") {
      # TigerVNC titles its window "<desktop name> - TigerVNC"; vnc.sh names the desktop.
      return(tryCatch(rpa_window("^CardioSys - TigerVNC$", regex = TRUE), error = function(e) NULL))
    }
    w <- rpa_windows()
    w <- w[w$class_name == "TscShellContainerClass" & startsWith(w$name, host), , drop = FALSE]
    if (!nrow(w)) return(NULL)
    tryCatch(rpa_window(sprintf("^%s", gsub(".", "\\.", host, fixed = TRUE)), class_name = "TscShellContainerClass",
                        pid = w$pid[1], regex = TRUE), error = function(e) NULL)
  }
  # What OCR reads and clicks go into: the client window, or for Chrome its page area only (the
  # tab strip and address bar hold text of their own).
  view <- function(ctx) if (browser && !is.null(ctx$view)) ctx$view else ctx$main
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
  # The VNC clients are the same: the TigerVNC viewer and noVNC (resize=off) draw the session
  # 1:1 and scroll it in a smaller window. Guacamole scales it to fit the page, up as well as
  # down (1.18 in a maximised window here), and OCR missed the Search button in the upscaled
  # picture; so its window is opened with a page area of exactly the session's size.
  too_small <- function(ctx) {
    sz <- as.integer(strsplit(ctx$session %||% "0 0", " ")[[1]])
    if (browser) {
      i <- info(view(ctx))
      return((i$right - i$left) < sz[1] || (i$bottom - i$top) < sz[2])
    }
    i <- info(ctx$main)
    (i$right - i$left) < sz[1] + 10 || (i$bottom - i$top) < sz[2] + 30
  }
  ensure_shown <- function(ctx) {
    mini <- minimised(ctx)
    if (!mini && !too_small(ctx)) return(invisible(FALSE))
    t0 <- Sys.time()
    if (mini) {
      rpa_window_restore(ctx$main)
      rpa_wait_for(function() if (!minimised(ctx)) TRUE else NULL, timeout = 10, interval = 0.1,
                   label = sprintf("%s window restored", client_label))
    }
    if (too_small(ctx)) {
      rpa_window_maximize(ctx$main)
      rpa_wait_for(function() if (!too_small(ctx)) TRUE else NULL, timeout = 10, interval = 0.1,
                   label = sprintf("%s big enough for the session", client_label))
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
    ctx$ocr <- rpa_ocr(view(ctx), scale = 2)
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
    r <- info(view(ctx))
    pad <- if (browser) c(2, 2) else c(8, 30)   # a page area has no frame or title bar
    if (x < r$left + pad[1] || x > r$right - pad[1] || y < r$top + pad[2] || y > r$bottom - pad[1]) {
      stop(sprintf("click point (%.0f, %.0f) is outside the %s", x, y, client_label), call. = FALSE)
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
    # rpa_type() focuses its target first. In Chrome the target is the page area, the element
    # that holds the session's canvas, not the whole window.
    rpa_type(view(ctx), text, mode = "scancode", delay_ms = 15L, secret = secret)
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
    # In a narrow Tk Save dialog OCR at scale 2 read nothing of the File name entry, and at
    # scale 1 it read "-tk/CP-2026-0017 cath report.pdfi". So one read at scale 1 as well.
    typed_in(screen(ctx, max_age = 0)$text, text) || typed_in(rpa_ocr(view(ctx), scale = 1)$text, text)
  }
  typed_in <- function(words, text) {
    t <- ocr_fold(text)
    w <- vapply(words, ocr_fold, "")
    # Tk's text caret sits right after the typed text, and OCR has read it as one more letter
    # ("cardio1" + caret read as "cardioll"). It blinks, so some reads have it and some do not.
    # So a word may end in one extra bar (folded to "1") when the rest is the whole value or,
    # for a long value the entry shows only the end of, the end of it.
    cut <- ifelse(endsWith(w, "1"), substr(w, 1L, nchar(w) - 1L), NA_character_)
    any(w == t) || any(cut == t, na.rm = TRUE) ||
      any(nchar(w) >= min(nchar(t), 16L) & vapply(w, grepl, NA, x = t, fixed = TRUE)) ||
      any(!is.na(cut) & nchar(cut) >= 16L & endsWith(t, ifelse(is.na(cut), "", cut)))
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

  # Tk's file dialog: its buttons (Save, Cancel) are at the right, below the dialog's title.
  # The title starts with "Save", so only words well below it count. (OCR has missed the
  # "File name:" label while the entry's text was selected, so the title is the anchor.)
  tk_dialog_button <- function(ctx, word) {
    t <- find(ctx, "Save report as", max_age = 0)
    if (!nrow(t)) stop("the Save dialog's title was not read on screen", call. = FALSE)
    m <- find(ctx, sprintf("^%s$", word), regex = TRUE, max_age = 0)
    m <- m[m$y > t$y[1] + 40 & m$x > t$x[1], , drop = FALSE]
    if (!nrow(m)) stop(sprintf("the Save dialog's %s button was not read on screen", word), call. = FALSE)
    click_at(ctx, m$center_x[1], m$center_y[1])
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
    # The file named before "already exists" must be this row's report. Only the prompt's own
    # text counts: the Save dialog behind it shows "cath_report.pdf" too. OCR has split the
    # name ("CP-2026-0005 cat h_report.pdf"), so spaces, underscores and quotes are dropped
    # from both before comparing.
    squash <- function(x) gsub("[[:space:]_\"'`]", "", ocr_fold(x))
    if (p == "already exists" &&
        !grepl(squash(paste0(ctx$proc, "_cath_report.pdf")), squash(sub("already exists.*$", "", text)), fixed = TRUE)) {
      stop(sprintf("A prompt in the remote session asks to replace a file that is not the runner's report: '%s'",
                   substr(text, 1, 160)), call. = FALSE)
    }
    buttons <- if (grepl(yes_no, text, ignore.case = TRUE)) c("Yes", "No") else "OK"
    ans <- cis_choose(ctx, text, buttons)
    pat <- if (ans == "OK") "^[O0]K$" else sprintf("^%s$", ans)
    near <- function(words) {
      b <- rpa_find_text(pat, regex = TRUE, all = TRUE, words = words)
      b[b$y > m$y & b$y < m$y + 220 & abs(b$center_x - m$center_x) < 450, , drop = FALSE]
    }
    btn <- near(w)
    # Through the TigerVNC viewer, OCR at scale 2 read Tk's overwrite prompt and its No button
    # but not Yes, poll after poll; at scale 1 it read Yes. One read at scale 1 before giving up.
    if (!nrow(btn)) btn <- near(rpa_ocr(view(ctx), scale = 1))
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
    # Not for Guacamole: its window is never maximised, so restoring it shrinks nothing.
    if (client == "guac") return(invisible())
    ctx$pending_shrink <- new.env()
    ctx$pending_shrink$t0 <- Sys.time()
    rpa_window_restore(ctx$main)
    rpa_wait_for(function() if (too_small(ctx)) TRUE else NULL, timeout = 5, interval = 0.05, label = sprintf("%s shrunk", client_label))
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
    rpa_wait_for(function() if (minimised(ctx)) TRUE else NULL, timeout = 5, interval = 0.05, label = sprintf("%s minimised", client_label))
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

  # ---- VNC: the session side, then the client ------------------------------------------------
  show <- function(out) if (length(out)) cat(paste0("  ", out, "\n"), sep = "")
  vnc_secret <- function() {
    f <- file.path(vnc_dir, "secret")
    if (!file.exists(f)) stop(sprintf("no VNC password in %s (vnc.sh server start makes it)", vnc_dir), call. = FALSE)
    readLines(f, warn = FALSE)[1]
  }
  vnc_start <- function(ctx) {
    dir.create(vnc_dir, recursive = TRUE, showWarnings = FALSE)
    vnc_user <<- if (!is.null(user)) user else wsl(c("id", "-un"))[1]
    show(vnc_sh("prepare", root_user = TRUE))
    show(vnc_sh("server", "start"))
    if (client == "novnc") show(vnc_sh("novnc", "start"))
    if (client == "guac") {
      # Docker is root's in the distro. Containers left by an earlier run are reused.
      up <- wsl(c("docker", "ps", "-q", "-f", "name=^cis-guac$"), root_user = TRUE)
      if (!length(up) || !nzchar(up[1])) show(vnc_sh("guac", "start", root_user = TRUE, timeout = 180))
      else cat("  guacamole containers already up\n")
    }
  }
  vncviewer_start <- function(ctx) {
    exe <- Sys.getenv("CIS_VNCVIEWER", "")
    if (!nzchar(exe)) exe <- unname(Sys.which("vncviewer"))
    if (!nzchar(exe) || !file.exists(exe)) {
      stop("no TigerVNC viewer: set CIS_VNCVIEWER to its vncviewer64-<version>.exe (stress/vnc/README.md)", call. = FALSE)
    }
    if (is.null(client_window())) {
      # -passwd: the VNC password file, so nothing is typed. -RemoteResize=0: the session keeps
      # its size whatever the window does. The window opens small; the first screen read
      # maximises it, and the shrink disturbance restores it to this size again.
      # Started from R, Windows lists the viewer by its 8.3 name (VNCVIE~1.EXE); the remote-client
      # check needs winrpa's process list to give the long name back (src/recorder.cpp).
      rpa_launch(exe, args = c("-passwd", shQuote(normalizePath(file.path(vnc_dir, "passwd")), type = "cmd"),
                               "-RemoteResize=0", "-geometry", "900x600+40+40", "127.0.0.1::5901"))
    }
    rpa_wait_for(function() if (!is.null(client_window())) TRUE else NULL, timeout = 20, interval = 0.2,
                 label = "the TigerVNC viewer window")
    client_window()
  }
  # The page's DOM, as a selector-based script sees it: element and input counts, its text, and
  # the biggest canvas (the session's picture).
  dom_js <- paste0(
    "(() => { const c = [...document.querySelectorAll('canvas')].map(e => [e.width, e.height]);",
    " c.sort((a, b) => b[0] * b[1] - a[0] * a[1]); const t = document.body ? document.body.innerText : '';",
    " return [c.length ? c[0][0] + 'x' + c[0][1] : '', c.length, document.getElementsByTagName('*').length,",
    " document.querySelectorAll('input,textarea,select,button').length, t.length,",
    " /Procedure no|User ID|Haemodynamics|Catheterisation/.test(t)].join('|'); })()")
  dom_state <- function(ctx) {
    v <- strsplit(as.character(rpa_web_eval(ctx$web, dom_js)), "|", fixed = TRUE)[[1]]
    list(canvas = v[1], canvases = as.integer(v[2]), elements = as.integer(v[3]), inputs = as.integer(v[4]),
         text = as.integer(v[5]), app_text = identical(v[6], "true"))
  }
  # Chrome's page area: a Pane of the window's own class inside it (the installed Chrome has no
  # Chrome_RenderWidgetHostHWND here; older builds have one).
  page_area <- function(main) {
    kids <- tryCatch(rpa_find_all(main, class_name = "Chrome_WidgetWin_1", max_results = 5L), error = function(e) list())
    for (k in kids) if (identical(info(k)$control_type, "Pane")) return(k)
    tryCatch(rpa_find(main, class_name = "Chrome_RenderWidgetHostHWND"), error = function(e) NULL)
  }
  browser_start <- function(ctx) {
    prof <- file.path(tempdir(), "cis-vnc-chrome")
    dir.create(file.path(prof, "Default"), recursive = TRUE, showWarnings = FALSE)
    # No "Save password?" bubble over the page after the Guacamole sign-in.
    writeLines('{"credentials_enable_service":false,"profile":{"password_manager_enabled":false}}',
               file.path(prof, "Default", "Preferences"))
    # Small at first, like the viewer: the first screen read maximises it. Guacamole's window
    # instead gets a page area of the session's size (the frame takes 16x95 pixels here).
    win <- if (client == "guac") {
      sz <- as.integer(strsplit(ctx$session %||% "1280 800", " ")[[1]])
      sprintf("--window-size=%d,%d", sz[1] + 16L, sz[2] + 95L)
    } else "--window-size=1000,700"
    ctx$web <- rpa_web_launch("chrome", headless = FALSE, url = vnc_url, profile = prof, timeout = 30,
                              args = c(win, "--window-position=40,40",
                                       "--force-device-scale-factor=1", "--no-default-browser-check",
                                       "--disable-features=Translate",
                                       # Covered by other windows, Chrome marks the page hidden;
                                       # noVNC's password dialog then stops half-way through its
                                       # fade-in (reproduced by covering the window). Keep it shown.
                                       "--disable-backgrounding-occluded-windows",
                                       # Guacamole asks to read the clipboard, and Chrome's bubble
                                       # for that covers the page: deny such prompts unshown.
                                       "--deny-permission-prompts"))
    pw <- vnc_secret()
    # Type into a sign-in input and read its length back (never the value): a field that took
    # the keys only in part would fail the sign-in later with a vaguer error.
    enter <- function(css, text, secret = FALSE) {
      for (try in 1:3) {
        # A failed secret entry says only that it failed (the text must not leak), so print the
        # input's state, never its value, and try again.
        typed <- tryCatch({ rpa_web_type(ctx$web, text, css = css, clear = TRUE, secret = secret); TRUE },
                          error = function(e) {
          st <- tryCatch(rpa_web_eval(ctx$web, sprintf(paste0(
            "(() => { const e = document.querySelector(\"%s\"), s = document.getElementById('noVNC_status');",
            " return e ? ['shown ' + (e.offsetParent !== null), 'disabled ' + e.disabled,",
            " 'focused ' + (document.activeElement === e), 'length ' + e.value.length,",
            " 'status ' + (s ? s.textContent : '')].join(', ') : 'no such input'; })()"), css)),
            error = function(e2) sprintf("state not read: %s", conditionMessage(e2)))
          cat(sprintf("  %s: %s (try %d; %s)\n", css, conditionMessage(e), try, st))
          Sys.sleep(0.5)
          FALSE
        })
        if (!typed) next
        n <- rpa_web_eval(ctx$web, sprintf("document.querySelector(\"%s\").value.length", css))
        if (identical(as.integer(n), nchar(text))) return(invisible(try))
        cat(sprintf("  %s took %s of %d characters; typing it again\n", css, format(n), nchar(text)))
      }
      stop(sprintf("the page's %s input did not take the text", css), call. = FALSE)
    }
    t0 <- Sys.time()
    if (client == "novnc") {
      # noVNC opens its password dialog (class noVNC_open) when the server asks for the
      # password, and closes it on any change of connection state. If a sign-in step fails,
      # print the dialog's state, the status line and what is at the button, and save the page.
      novnc_state_js <- paste0(
        "(() => { const d = document.getElementById('noVNC_credentials_dlg'),",
        " s = document.getElementById('noVNC_status'), b = document.getElementById('noVNC_credentials_button');",
        " const r = b ? b.getBoundingClientRect() : null;",
        " const h = r ? document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2) : null;",
        " return ['dialog ' + (d ? '\"' + d.className + '\"' : 'missing'),",
        " 'status ' + (s ? '\"' + s.className + '\" \"' + s.textContent + '\"' : 'missing'),",
        " 'button ' + (r ? Math.round(r.left) + ',' + Math.round(r.top) + ' ' + Math.round(r.width) + 'x' +",
        " Math.round(r.height) + ' ' + getComputedStyle(b).visibility : 'missing'),",
        " 'at its centre ' + (h ? h.tagName.toLowerCase() + (h.id ? '#' + h.id : '') : 'nothing'),",
        " 'page ' + innerWidth + 'x' + innerHeight + ' ' + document.visibilityState + (document.hasFocus() ? ' focused' : ' not focused')].join('; '); })()")
      stamp <- function() format(Sys.time(), "%H:%M:%OS2")
      novnc_fail <- function(what, e) {
        st <- tryCatch(rpa_web_eval(ctx$web, novnc_state_js), error = function(e2) sprintf("state not read: %s", conditionMessage(e2)))
        dir.create(ctx$log_dir, recursive = TRUE, showWarnings = FALSE)
        png <- file.path(ctx$log_dir, sprintf("novnc_signin_%s.png", format(Sys.time(), "%Y%m%d_%H%M%S")))
        png <- tryCatch(rpa_web_screenshot(ctx$web, png), error = function(e2) sprintf("not saved: %s", conditionMessage(e2)))
        cat(sprintf("  noVNC sign-in at %s: %s failed: %s\n    %s\n    page screenshot: %s\n",
                    stamp(), what, conditionMessage(e), st, png))
        stop(sprintf("noVNC sign-in: %s: %s", what, conditionMessage(e)), call. = FALSE)
      }
      novnc_signin <- function() {
        # Two starts timed out here with the dialog open in the DOM but its fade-in not finished
        # (the button still visibility:hidden, noVNC's transition layer on top). The one that
        # logged the page's visibility had it "hidden", and covering Chrome's window reproduces
        # this. The launch flag in browser_start keeps the page shown.
        tryCatch(rpa_web_wait_selector(ctx$web, css = "#noVNC_credentials_dlg.noVNC_open #noVNC_password_input", timeout = 20),
                 error = function(e) novnc_fail("waiting for the password dialog", e))
        cat(sprintf("  noVNC password dialog open at %s\n", stamp()))
        tryCatch(enter("#noVNC_password_input", pw, secret = TRUE),
                 error = function(e) novnc_fail("typing the password", e))
        cat(sprintf("  noVNC password typed at %s\n", stamp()))
        tryCatch(rpa_web_click(ctx$web, css = "#noVNC_credentials_button"),
                 error = function(e) novnc_fail("clicking Send credentials", e))
      }
      # Two 9-round runs stopped here, once typing the password ("Failed to input secret text")
      # and once at the Send button ("not visible"); the cause was not found. A failed sign-in
      # leaves the state above, then the page is reloaded (noVNC connects again) and signed in once more.
      for (attempt in 1:2) {
        done <- tryCatch({ novnc_signin(); TRUE }, error = function(e) {
          if (attempt == 2) stop(e)
          cat("  noVNC sign-in, attempt 1 failed; reloading the page and signing in again\n")
          FALSE
        })
        if (done) break
        try(rpa_web_eval(ctx$web, "location.reload()"), silent = TRUE)
        Sys.sleep(1)
      }
    } else {
      # The web app deploys in about 10 s after its container starts.
      rpa_web_wait_selector(ctx$web, css = "input[name='username']", timeout = 90)
      enter("input[name='username']", "cardio")
      enter("input[name='password']", pw, secret = TRUE)
      # Read back that the form was sent (a new api/tokens request, or the route moved on) and
      # click again if not: in probes the first click after typing produced no DOM events.
      tokens_js <- paste0("performance.getEntriesByType('resource').filter(e => e.name.indexOf('api/tokens') >= 0).length",
                          " + (location.hash === '#/' ? 0 : 1000)")
      n0 <- as.integer(rpa_web_eval(ctx$web, tokens_js))
      sent <- FALSE
      for (try in 1:4) {
        # Click Login, then press Enter in the password field (which submits the same form), and
        # so on. The first click sent nothing in most starts, and on a just-started container
        # even after 30 s; the cause was not found. Enter sent it in all but one start, where a
        # click, Enter and a click all failed.
        if (try %% 2 == 0) rpa_web_press(ctx$web, "Enter", css = "input[name='password']") else rpa_web_click(ctx$web, css = "input.login")
        sent <- isTRUE(tryCatch(rpa_wait_for(function() if (as.integer(rpa_web_eval(ctx$web, tokens_js)) > n0) TRUE else NULL,
                                             timeout = 2, interval = 0.1, label = "the sign-in request"),
                                error = function(e) FALSE))
        if (sent) {
          if (try > 1) cat(sprintf("  the sign-in form was sent by %s (try %d)\n", if (try %% 2 == 0) "Enter in the password field" else "the Login click", try))
          break
        }
        # What the page shows at the button (never the field values: their lengths only).
        st <- tryCatch(rpa_web_eval(ctx$web, paste0(
          "(() => { const b = document.querySelector('input.login'), u = document.querySelector(\"input[name='username']\"),",
          " p = document.querySelector(\"input[name='password']\"), r = b ? b.getBoundingClientRect() : null,",
          " h = r ? document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2) : null;",
          " return ['hash ' + location.hash, 'tokens requests ' + performance.getEntriesByType('resource')",
          ".filter(e => e.name.indexOf('api/tokens') >= 0).length, 'resources ' + performance.getEntriesByType('resource').length,",
          " 'user length ' + (u ? u.value.length : 'none'), 'password length ' + (p ? p.value.length : 'none'),",
          " 'button ' + (r ? Math.round(r.left) + ',' + Math.round(r.top) + ' ' + Math.round(r.width) + 'x' + Math.round(r.height)",
          " + (b.disabled ? ' disabled' : '') : 'missing'), 'at its centre ' + (h ? h.tagName.toLowerCase() + (h.className ? '.' +",
          " String(h.className).split(' ').join('.') : '') : 'nothing'), 'focused ' + (document.activeElement ?",
          " document.activeElement.tagName.toLowerCase() + (document.activeElement.name ? '[' + document.activeElement.name + ']' : '') : 'none'),",
          " 'login error ' + JSON.stringify((document.querySelector('.login-ui .login-error') || {}).textContent || '')].join('; '); })()")),
          error = function(e) sprintf("state not read: %s", conditionMessage(e)))
        cat(sprintf("  %s sent nothing (try %d; %s)\n", if (try %% 2 == 0) "Enter" else "the Login click", try, st))
      }
      if (!sent) {
        png <- file.path(ctx$log_dir, sprintf("guac_login_%s.png", format(Sys.time(), "%Y%m%d_%H%M%S")))
        dir.create(ctx$log_dir, recursive = TRUE, showWarnings = FALSE)
        png <- tryCatch(rpa_web_screenshot(ctx$web, png), error = function(e) sprintf("not saved: %s", conditionMessage(e)))
        cat(sprintf("  page screenshot: %s\n", png))
        stop("the Guacamole Login button did not send the sign-in form", call. = FALSE)
      }
    }
    sz <- sub(" ", "x", ctx$session)
    # Guacamole draws into canvases rounded up to 64-pixel tiles (1280x832 for 1280x800) and
    # scales its display to the page; the display's own elements carry the remote size.
    guac_size_js <- paste0("(() => { let b = ''; let a = 0; for (const e of document.querySelectorAll('.display *')) {",
                           " const w = parseInt(e.style.width), h = parseInt(e.style.height);",
                           " if (w > 0 && h > 0 && w * h > a) { a = w * h; b = w + 'x' + h; } } return b; })()")
    # The web client's own status line says when the server refused it: stop on that at once.
    # Guacamole showed "Invalid Login" in .login-error for a wrong password in a probe; its
    # notification title for a failed connection is watched too, but was never seen here.
    refused_js <- if (client == "novnc") {
      "(function(){var s=document.getElementById('noVNC_status');return s?s.textContent:''})()"
    } else {
      "(function(){var s=document.querySelector('.login-ui .login-error, .notification .title');return s?s.textContent:''})()"
    }
    rpa_wait_for(function() {
      d <- tryCatch(dom_state(ctx), error = function(e) NULL)
      if (!is.null(d) && identical(d$canvas, sz)) return(TRUE)
      if (client == "guac" && identical(tryCatch(as.character(rpa_web_eval(ctx$web, guac_size_js)), error = function(e) ""), sz)) return(TRUE)
      msg <- tryCatch(rpa_web_eval(ctx$web, refused_js), error = function(e) "")
      if (is.character(msg) && grepl("fail|invalid|denied|incorrect", msg, ignore.case = TRUE)) {
        stop(sprintf("the %s did not connect: %s", client_label, trimws(msg)), call. = FALSE)
      }
      NULL
    }, timeout = 30, interval = 0.2, label = sprintf("the session's %s canvas in the page", sz))
    ctx$connect_s <- round(secs(t0), 2)
    if (client == "guac") {
      # Read back the scale Guacamole draws the session at: OCR needs it 1:1.
      k <- rpa_web_eval(ctx$web, paste0("(() => { for (const e of document.querySelectorAll('.display *')) {",
                                        " const m = /scale\\(([0-9.]+)/.exec(e.style.transform); if (m) return m[1]; } return '1'; })()"))
      cat(sprintf("  Guacamole display scale: %s\n", k))
      if (abs(as.numeric(k) - 1) > 0.005) stop(sprintf("Guacamole draws the session at scale %s, not 1:1", k), call. = FALSE)
    }
    ctx$main <- rpa_web_window(ctx$web)
    ctx$view <- page_area(ctx$main)
    if (is.null(ctx$view)) {
      cat("  Chrome's page area not found by UI Automation: OCR reads the whole window\n")
    } else {
      i <- info(ctx$view)
      cat(sprintf("  Chrome's page area: %s at (%d, %d) %dx%d\n", i$class_name, i$left, i$top, i$right - i$left, i$bottom - i$top))
    }
    cat(sprintf("  %s signed in through CDP and connected in %.2f s\n", client_label, ctx$connect_s))
    ctx$main
  }

  list(
    access_path = "remote:ocr+keys",

    launch = function(ctx, root, direct) {
      ctx$disturb <- list()
      ctx$row_i <- 0L
      if (client == "mstsc") show(wsl(c("sh", paste0(rdp_dir, "/prepare.sh")), root_user = TRUE)) else vnc_start(ctx)
      # The distro stops a few seconds after its last wsl.exe client exits, and the xrdp session
      # (and the logged-in desktop) with it. Keep one client attached; it is left running for
      # later runs, so the session survives between them (stress/rdp/README.md).
      if (!length(wsl(c("pgrep", "-f", "^sleep (86399|infinity)$")))) {
        system2("wsl.exe", c("-d", distro, if (!is.null(user)) c("-u", user), "-e", "sleep", "86399"),
                wait = FALSE, stdout = FALSE, stderr = FALSE)
      }
      if (client == "mstsc") {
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
      }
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
      if (client == "vncviewer") ctx$main <- vncviewer_start(ctx)
      if (browser) browser_start(ctx)
      ctx$pid <- info(ctx$main)$pid
      cat(sprintf("  %s pid %d, session %s (%s), clock skew %.2f s\n", client, ctx$pid, ctx$display, ctx$session, skew))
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
      # In a browser client the page is what a script finds: its DOM holds the web client and one
      # canvas, nothing of the app, and winrpa does not know it for a remote session, so the
      # searches wait out their timeouts. Recorded, not gated (only the F-pass applies there).
      if (browser) {
        ctx$dom <- dom_state(ctx)
        cat(sprintf("  page DOM: %d elements, %d inputs, %d characters of text, %d canvas(es), biggest %s; app text in the DOM: %s\n",
                    ctx$dom$elements, ctx$dom$inputs, ctx$dom$text, ctx$dom$canvases, ctx$dom$canvas, ctx$dom$app_text))
        if (ctx$dom$app_text) stop("the page's DOM holds the app's text: this is not the canvas case", call. = FALSE)
      }
      ctx$xpass <- list(
        wait_find = probe(function() rpa_wait_find(view(ctx), name = "User ID", timeout = if (browser) 5 else 30)),
        find = probe(function() rpa_find(view(ctx), name = "Log in", control_type = "Button"))
      )
      ctx$xpass_client <- rpa_remote_client(ctx$main)
      for (p in names(ctx$xpass)) {
        x <- ctx$xpass[[p]]
        cat(sprintf("  %s %s: %s after %.2f s%s\n", if (browser) "selector probe" else "X-pass", p, x$class, x$seconds,
                    if (nzchar(x$message)) paste0(" - ", substr(gsub("\\s+", " ", x$message), 1, 110)) else ""))
        if (!browser && (!x$remote || x$seconds >= 5)) stop(sprintf("X-pass failed: %s did not stop with winrpa_remote_session within 5 s", p), call. = FALSE)
      }
      # Keys must not go to the web client's own sign-in inputs: take focus off them. The first
      # click on the session's picture (the user ID box below) gives the canvas the keyboard.
      if (browser) rpa_web_eval(ctx$web, "document.activeElement && document.activeElement.blur(), true")
      # F-pass from here on. The sign-in inputs sit under their labels.
      u <- wait_word(ctx, "User ID", timeout = 40)[1L, ]
      below <- if (app == "electron") 20 else 16
      click_at(ctx, u$x + 60, u$y + u$height + below)
      Sys.sleep(0.1)
      # Is the session clipboard there? Type the user ID and try to copy it back.
      clear_field()
      type_text(ctx, "cardio1")
      # CIS_RDP_CLIPBOARD=0: OCR read-back from the start, as after the clipboard stops answering.
      if (identical(Sys.getenv("CIS_RDP_CLIPBOARD"), "0")) {
        ctx$clip_ok <- FALSE
        cat("  session clipboard: not used (CIS_RDP_CLIPBOARD=0); OCR read-back\n")
      } else {
        ctx$clip_ok <- TRUE
        got <- read_field(ctx)
        ctx$clip_ok <- identical(got, "cardio1")
        cat(sprintf("  session clipboard read-back: %s\n", if (ctx$clip_ok) "works" else sprintf("no (read '%s'); OCR read-back instead", got)))
      }
      if (!ctx$clip_ok) cis_until(ctx, function() typed_seen(ctx, "cardio1"), timeout = 3, label = "typed user ID on screen")
      p <- wait_word(ctx, "Password")[1L, ]
      fill(ctx, p$x + 60, p$y + p$height + below, cis_password(), secret = TRUE)
      click_word(ctx, "^Log in$", regex = TRUE)
      # Through the TigerVNC viewer OCR has missed the Search button on a home screen that was
      # fully drawn (scale 2, unscaled session), so the search box's label counts as well.
      cis_until(ctx, function() seen(ctx, home_proof) &&
                  (seen(ctx, "^Search$", regex = TRUE) || seen(ctx, "Procedure no.")),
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
      if (app == "electron") {
        # GTK's Save dialog lists the folder's files that match the typed name under the Name
        # box. With this row's report already there from an earlier run, the list stayed open
        # and the dialog stayed up after Enter, and after a second Enter too (screenshots of the
        # failed rows). With no such file (the 1-round trials) Enter saved every time. So the
        # runner's own earlier copy goes before the dialog opens.
        old <- file.path(ctx$out_dir, paste0(ctx$proc, "_cath_report.pdf"))
        if (file.exists(old) && !file.remove(old)) stop("could not remove the earlier ", basename(old), call. = FALSE)
      }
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
      saved <- function() file.exists(path) && file.mtime(path) >= started - 2 && !seen(ctx, "Save report as")
      cis_until(ctx, saved, timeout = 20, label = "PDF on disk")
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        # After a failed row: close a Save dialog or menu the row left open in the session.
        if (seen(ctx, "Save report as") || (app == "tk" && seen(ctx, "Export PDF"))) {
          key("escape")
          forget(ctx)
          closed <- tryCatch(cis_until(ctx, function() !seen(ctx, "Save report as"), timeout = 3, label = "Save dialog closed"),
                             error = function(e) FALSE)
          if (isFALSE(closed) && app == "tk" && seen(ctx, "Save report as")) {
            cat(sprintf("  %s: Save dialog still open after Escape; clicking its Cancel button\n", ctx$proc))
            tk_dialog_button(ctx, "Cancel")
            tryCatch(cis_until(ctx, function() !seen(ctx, "Save report as"), timeout = 3, label = "Save dialog closed"),
                     error = function(e) NULL)
          }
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
      # Leave mstsc and the xrdp session up for the next run (a new one needs a password). The
      # VNC clients are closed: they reconnect from the password file. The VNC server, noVNC and
      # Guacamole stay up (stress/vnc/README.md stops them).
      if (client == "vncviewer" && !is.na(ctx$pid %||% NA)) {
        try(rpa_window_close(ctx$main), silent = TRUE)
        tryCatch(rpa_wait_for(function() if (is.null(client_window())) TRUE else NULL, timeout = 5, interval = 0.1,
                              label = "the TigerVNC viewer closed"),
                 error = function(e) try(tools::pskill(ctx$pid), silent = TRUE))
      }
      if (browser && !is.null(ctx$web)) try(rpa_web_close(ctx$web), silent = TRUE)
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
        x <- do.call(rbind, lapply(names(ctx$xpass), function(p) data.frame(client = client, probe = p, ctx$xpass[[p]][c("seconds", "class", "remote")])))
        utils::write.csv(x, file.path(ctx$out_dir, "xpass.csv"), row.names = FALSE)
      }
      if (!is.null(ctx$dom)) {
        utils::write.csv(data.frame(client = client, connect_s = ctx$connect_s %||% NA, ctx$dom),
                         file.path(ctx$out_dir, "page_dom.csv"), row.names = FALSE)
      }
    }
  )
}
