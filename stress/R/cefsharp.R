# CardioSys in CefSharp: the Electron page (stress/electron/renderer) in a .NET host that embeds
# Chromium through CEF, once as a WinForms control (stress/cefsharp/forms) and once as a WPF
# control (stress/cefsharp/wpf). The robot is not told how to reach the page: at sign-in it
# finds out, the way it must with a vendor's CEF app it did not build.
#
#   1. CDP, only if the vendor turned it on. CefSettings.RemoteDebuggingPort opens a DevTools
#      port in the app's own process. The adapter lists the TCP ports the process listens on
#      (netstat), asks each for /json/version, and if one answers as Chrome it drives the page
#      over CDP with the Electron adapter.
#   2. UIA. CefSharp.WinForms puts Chromium in a real child window, and Chromium answers UIA
#      clients on demand: the page is a RootWebArea with DOM ids as AutomationIds, with or
#      without --force-renderer-accessibility. The WebView2 UIA adapter drives it unchanged.
#   3. OCR. CefSharp.Wpf renders offscreen into a bitmap that WPF draws as one Image: no
#      Chromium window, so no tree to bridge, and --force-renderer-accessibility changes
#      nothing. The page is then read by OCR and driven by mouse clicks and unicode SendInput
#      (the F-pass channel), like the canvas build, except that the fields are real <input>s,
#      so what was typed can also be copied back with Ctrl+A, Ctrl+C.
# Either way the session warning and Save As are native (MessageBox, SaveFileDialog) and go to
# the shared code.

# TCP ports a process listens on (netstat -ano), local only.
listen_ports <- function(pid) {
  out <- tryCatch(system2("netstat", c("-ano", "-p", "TCP"), stdout = TRUE), error = function(e) character())
  out <- grep("LISTENING", out, value = TRUE)
  f <- strsplit(trimws(out), "\\s+")
  f <- f[vapply(f, function(x) length(x) >= 5L && x[[5]] == as.character(pid), logical(1))]
  ports <- as.integer(sub(".*:", "", vapply(f, `[[`, "", 2)))
  sort(unique(ports[!is.na(ports)]))
}

# Does this local port answer as a Chrome DevTools endpoint?
cdp_answers <- function(port) {
  con <- url(sprintf("http://127.0.0.1:%d/json/version", port))
  on.exit(close(con))
  txt <- tryCatch(paste(suppressWarnings(readLines(con, warn = FALSE)), collapse = ""), error = function(e) "")
  grepl("webSocketDebuggerUrl", txt, fixed = TRUE)
}

cef_adapter <- function(root, host = c("forms", "wpf")) {
  host <- match.arg(host)
  ad <- new.env()
  inner <- NULL
  found <- list(ports = integer(), port = NA_integer_, uia = NA, elements = NA_integer_, images = NA_integer_)
  ad$access_path <- "undetected"

  ad$login <- function(ctx) {
    w <- rpa_wait_window(cis_signin, timeout = 40)
    pid <- info(w)$pid
    # 1. A DevTools port in the app's own process. Chromium opens it before the first page
    #    loads; give it a moment in case the sign-in title came first.
    ports <- integer()
    t0 <- Sys.time()
    repeat {
      ports <- listen_ports(pid)
      if (length(ports) || secs(t0) > 3) break
      Sys.sleep(0.25)
    }
    found$ports <<- ports
    cdp <- Filter(cdp_answers, ports)
    # Is the page in UIA? Asked on every variant, so the report shows what each host gives a
    # robot that has no DevTools port.
    user <- tryCatch(rpa_wait_find(w, automation_id = "user", timeout = if (length(cdp)) 5 else 10), error = function(e) NULL)
    found$uia <<- !is.null(user)
    found$elements <<- length(rpa_find_all(w, max_results = 5000L))
    found$images <<- length(rpa_find_all(w, control_type = "Image", max_results = 100L))
    if (length(cdp)) {
      found$port <<- cdp[[1]]
      inner <<- electron_adapter(port = cdp[[1]])
      ad$access_path <- "cdp(detected)+uia"
    } else {
      # 2. The page in UIA: the user box by its DOM id, under a RootWebArea.
      if (!is.null(user)) {
        inner <<- webview2_uia_adapter()
        ad$access_path <- "uia(detected)"
      } else {
        # 3. Nothing but pixels.
        inner <<- cef_ocr_adapter(root)
        ad$access_path <- "ocr+sendinput(detected)"
        ad$verify <- inner$verify
      }
    }
    message(sprintf("  access: %s; listening ports %s; CDP port %s; page in UIA %s (%s elements, %s Image)",
                    ad$access_path, if (length(ports)) paste(ports, collapse = ",") else "none",
                    found$port, found$uia, found$elements, found$images))
    # CDP signs in without the window in front, but its clicks are real mouse input at screen
    # points, and winrpa refuses a click another window covers. Bring the app forward first.
    tryCatch(rpa_window_focus(w), error = function(e) NULL)
    inner$login(ctx)
    if (!is.null(ctx$main)) tryCatch(rpa_window_focus(ctx$main), error = function(e) NULL)
  }
  for (f in c("search", "open", "tab", "export", "home"))
    local({ g <- f; ad[[g]] <- function(...) inner[[g]](...) })
  ad$report <- function(ctx) {
    cat(sprintf("  CefSharp %s: access %s; listening ports %s; CDP port %s; page in UIA %s (%s elements, %s Image)\n",
                host, ad$access_path, if (length(found$ports)) paste(found$ports, collapse = ",") else "none",
                found$port, found$uia, found$elements, found$images))
    if (!is.null(inner$report)) inner$report(ctx)
  }
  ad
}

# The OCR fallback: the page as pixels in the window. Positions are found from words OCR reads
# (labels, button captions), never from fixed screen coordinates; the offsets used are the
# page's own CSS layout (stress/electron/renderer/style.css), which does not change with the
# window size.
cef_ocr_adapter <- function(root) {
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
  # A blue button: its strip read on its own, larger, and the word clicked.
  click_blue <- function(ctx, word, region) {
    b <- rpa_find_text(word, words = read_region(ctx, region))
    if (!nrow(b)) stop(sprintf("OCR did not read the '%s' button", word), call. = FALSE)
    click_at(b$center_x[1], b$center_y[1])
    forget(ctx)
    invisible(b)
  }
  # OCR confuses O/0, S/5 and I/l/1/| and drops spaces: compare on a folded form.
  fold <- function(x) gsub("S", "5", gsub("[IL|!]", "1", gsub("O", "0", toupper(gsub("\\s+", "", x)))))
  # The caret drawn beside the text may read as one more "1".
  shows <- function(read, want) {
    r <- fold(read); w <- fold(want)
    any(r == w | r == paste0(w, "1") | r == paste0("1", w))
  }
  copy_back <- function() {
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
  # Click the <input>, select what it holds, type; read it back by clipboard and by OCR of the
  # box alone. The password is not read back: Chromium does not copy a password field, and it
  # is drawn as bullets. Sign-in proves it.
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
        # A caret touching the text changes what OCR reads: at the end it can hide the last
        # character ("CP-2026-001" for "CP-2026-0014"), at the start it turns "C" into "P".
        # Tab moves focus on to the next control, so the field is read with no caret in it.
        # The read must be exactly the typed text; a second read at scale 3 if not.
        rpa_key_chord("tab")
        Sys.sleep(0.1)
        lines <- attr(read_region(ctx, box, scale = 2), "lines")
        if (!shows(lines, text)) lines <- attr(read_region(ctx, box, scale = 3), "lines")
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

  # ---- the in-page modal: a 420 px box over a dimmed page; title bar, text, then the buttons
  # along the bottom right.
  answer_inpage <- function(ctx) {
    if (is.null(ctx$main) && is.null(ctx$signin)) return(FALSE)
    o <- tryCatch(screen(ctx, max_age = 0.15), error = function(e) NULL)
    if (is.null(o) || !nrow(o)) return(FALSE)
    k <- NULL
    for (pr in prompts) { k <- rpa_find_text(pr, words = o); if (nrow(k)) break }
    if (is.null(k) || !nrow(k)) return(FALSE)
    k <- k[1, ]
    # The text starts 16 px in from the box's left edge; the box ends about 105 px below the
    # text's first line. Read the inside of the box only.
    box <- c(k$x - 14, k$y - 8, 414, 112)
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
    if (!nrow(hit)) hit <- find_btn(read_region(ctx, c(k$x + 250, k$y + 40, 160, 64)))   # the button row, larger
    if (!nrow(hit)) {
      message(sprintf("    in-page warning: '%s' button not read (%s)", ans, paste(lines, collapse = " | ")))
      return(FALSE)
    }
    click_at(hit$center_x[1], hit$center_y[1])
    cis_note_dialog(ctx, "in-page", text, ans)
    forget(ctx)
    tryCatch(rpa_wait_for(function() if (!seen(ctx, substr(text, 1, 16))) TRUE else NULL,
                          timeout = 3, interval = 0.05, label = "warning to close"), error = function(e) NULL)
    TRUE
  }

  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]
  # "Procedure no." beside the search field, not the results table's column heading below it.
  proc_label <- function(ctx) top_most(wait_word(ctx, "Procedure no."))
  on_line <- function(ctx, value, with = NULL, below = -Inf) {
    o <- screen(ctx)
    o <- o[o$y > below, , drop = FALSE]
    if (!nrow(o)) return(FALSE)
    lines <- fold(vapply(split(o$text, o$line), paste, "", collapse = " "))
    hit <- grepl(fold(value), lines, fixed = TRUE)
    if (!is.null(with)) hit <- hit & grepl(fold(with), lines, fixed = TRUE)
    any(hit)
  }
  # The results table starts under its "Cardiologist" heading.
  row_top <- function(ctx) { h <- find(ctx, "Cardiologist"); if (nrow(h)) max(h$y) + 8 else Inf }
  in_results <- function(ctx, value) on_line(ctx, value, NULL, row_top(ctx))
  proof <- c(Procedure = "Contrast volume", Haemodynamics = "Cardiac output",
             Medications = "Allergy status", Reports = "Catheterisation report")

  list(
    login = function(ctx) {
      ctx$answer_inpage <- answer_inpage
      ctx$on_fail <- function(ctx, label) cis_evidence(ctx, label, screen(ctx, max_age = 0))
      w <- rpa_wait_window(cis_signin, timeout = 30)
      ctx$signin <- w
      ctx$pid <- info(w)$pid
      cis_check_sandbox(ctx$pid)
      cis_close_explorer(ctx)
      rpa_window_focus(w)
      # The fields sit under their labels: 288 x 32, 16 px below the label's top.
      u <- wait_word(ctx, "User ID", timeout = 20)[1L, ]
      fill(ctx, u$x + 60, u$y + 32, c(u$x + 4, u$y + 20, 280, 26), "cardio1")
      p <- wait_word(ctx, "Password")[1L, ]
      fill(ctx, p$x + 60, p$y + 32, NULL, cis_password(), secret = TRUE)
      # "Log in" is the blue button under the password field.
      click_blue(ctx, "Log in", c(p$x - 4, p$y + 56, 296, 44))
      cis_until(ctx, function() {
        m <- tryCatch(rpa_window(cis_titles[[ctx$app]], pid = ctx$pid), error = function(e) NULL)
        if (!is.null(m) && on_screen(m)) ctx$main <- m
        !is.null(ctx$main) && seen(ctx, "Enter a procedure number")
      }, timeout = 40, label = "home view after splash")
    },

    search = function(ctx, proc_no) {
      cis_step(ctx, "search", function() {
        lab <- proc_label(ctx)
        # The field starts 93 px right of the label and is 179 x 35; Search is the blue
        # button right of it.
        fill(ctx, lab$x + 180, lab$center_y, c(lab$x + 97, lab$center_y - 14, 172, 28), proc_no)
        click_blue(ctx, "Search", c(lab$x + 278, lab$center_y - 20, 82, 40))
      }, function() ctx$not_found || in_results(ctx, proc_no))
      !ctx$not_found
    },

    open = function(ctx) {
      cis_step(ctx, "open", function() {
        # Select the results row by its procedure number, then Open (right of Search).
        m <- NULL
        rpa_wait_for(function() {
          o <- screen(ctx, max_age = 0)
          o <- o[o$y > row_top(ctx), , drop = FALSE]
          m <<- o[fold(o$text) == fold(ctx$proc), , drop = FALSE]
          if (nrow(m)) TRUE else NULL
        }, timeout = 5, interval = 0.05, label = sprintf("'%s' in the results row", ctx$proc))
        click_at(m$center_x[1], m$center_y[1])
        forget(ctx)
        Sys.sleep(0.1)
        s <- top_most(find(ctx, "Search", max_age = 0))
        if (!nrow(s)) stop("OCR did not read the Search button", call. = FALSE)
        click_blue(ctx, "Open", c(s$x + 50, s$y - 14, 100, 40))
      }, function() seen(ctx, "Haemodynamics") && !seen(ctx, "Procedure no."))
    },

    tab = function(ctx, t) {
      cis_step(ctx, paste("tab", t), function() {
        click_word(ctx, t)   # top-most match: the tab bar
      }, function() seen(ctx, proof[[t]]), timeout = 6)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        # Export PDF is the blue button under the Documents table.
        cf <- top_most(wait_word(ctx, "Consent form"))
        click_blue(ctx, "Export", c(cf$x - 20, cf$y + 28, 200, 50))
      }, function() !is.null(save_as_window(ctx$pid)), timeout = 8)
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        # After a failed step the home view may already be up (with results showing, so not
        # its empty-table hint): then there is nothing to click.
        if (!seen(ctx, "Procedure no.")) click_word(ctx, "(?<!\\S)Home(?!\\S)", regex = TRUE)
      }, function() seen(ctx, "Procedure no.") && !seen(ctx, "Haemodynamics"))
    },

    # F-pass: what OCR reads must be the record the robot asked for.
    verify = function(ctx, step) {
      r <- record(ctx)
      forget(ctx)
      checks <- switch(step,
        search = list(list(r$proc_no, NULL, TRUE), list(r$mrn, NULL, TRUE)),
        open = list(list(r$proc_no, r$procedure, FALSE)),   # the banner's second line
        home = list(list("Enter a procedure number", NULL, FALSE)),
        NULL)
      ok <- function(k) on_line(ctx, k[[1]], k[[2]], if (k[[3]]) row_top(ctx) else -Inf)
      want <- vapply(checks, function(k) paste(c(k[[1]], k[[2]]), collapse = " + "), "")
      # The host's status bar says "Saved <file>": read its strip on its own, at scale 3.
      if (step == "save") {
        sv <- find(ctx, "Saved", max_age = 0)
        line <- if (nrow(sv)) attr(read_region(ctx, c(sv$x[1] - 6, sv$y[1] - 6, 420, sv$height[1] + 12)), "lines") else character()
        if (!any(grepl(fold("Saved"), fold(line), fixed = TRUE) & grepl(fold(r$proc_no), fold(line), fixed = TRUE))) {
          Sys.sleep(0.3)
          sv <- find(ctx, "Saved", max_age = 0)
          line <- if (nrow(sv)) attr(read_region(ctx, c(sv$x[1] - 6, sv$y[1] - 6, 420, sv$height[1] + 12)), "lines") else character()
        }
        if (!any(grepl(fold("Saved"), fold(line), fixed = TRUE) & grepl(fold(r$proc_no), fold(line), fixed = TRUE))) {
          ev <- cis_evidence(ctx, "verify save", screen(ctx, max_age = 0))
          stop(sprintf("save: expected 'Saved %s_cath_report.pdf' for %s, OCR read '%s' (see %s)", r$proc_no, ctx$proc,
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
    }
  )
}
