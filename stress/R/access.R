# CardioSys in Microsoft Access: forms, a tab control, list boxes and a report in an .accdb,
# run in the free Microsoft 365 Access Runtime (access/build.ps1 writes the database; the
# runtime cannot design forms).
#
# What UIA sees: Access draws its controls itself (they have no window handles), but answers
# UIA for them. Text boxes are Edits named after their attached labels, the command buttons
# Buttons, the list boxes Lists with ListItems, and the tab control a Tab whose Value is the
# current page's caption. But:
#   - a text box refuses ValuePattern.SetValue, and UIA SetFocus does not move Access's focus,
#     so the adapter clicks into a box with the mouse and types;
#   - a control's value is committed only when focus leaves it, so the buttons that read the
#     boxes (Log in, Search) are clicked with the mouse, which moves focus;
#   - the Tab refuses SetValue and exposes only its current page: there are no TabItems to
#     select. The adapter reads the page captions on the tab strip by OCR and clicks one.
# Each record page is read back by OCR (F-pass read-back): the field labels and the patient's
# own values must read.

access_exe <- function() {
  for (d in c(Sys.getenv("ProgramFiles"), Sys.getenv("ProgramFiles(x86)"))) {
    p <- file.path(d, "Microsoft Office", "root", "Office16", "MSACCESS.EXE")
    if (file.exists(p)) return(p)
  }
  stop("MSACCESS.EXE not found: install the Microsoft 365 Access Runtime (see access/README.md)", call. = FALSE)
}
access_db <- function(root) file.path(root, "access", "build", "CardioSys.accdb")

access_adapter <- function(root) {
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character", encoding = "UTF-8")
  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]

  # The page area of the tab control: the strip of captions sits above it.
  # Access names a control "Detail Section, <name>" while it has the focus (and a list's
  # rows always), so match the name with or without that prefix.
  named <- function(name) sprintf("^(Detail Section, )?%s$", gsub("([^[:alnum:] ])", "[\\1]", name))   # "." -> "[.]"
  find_ctl <- function(w, name, type) try_find(w, name = named(name), control_type = type, regex = TRUE)
  tab_ctl <- function(ctx) rpa_find(ctx$main, name = named("tabRec"), control_type = "Tab", regex = TRUE)
  page <- function(ctx, t) try_find(ctx$main, name = t, control_type = "Custom", exact = TRUE)
  screen <- function(ctx, max_age = 0.3) {
    if (!is.null(ctx$ocr_t) && secs(ctx$ocr_t) < max_age) return(ctx$ocr)
    t0 <- Sys.time()
    ctx$ocr <- rpa_ocr(ctx$page_el, scale = 2)
    ctx$ocr_t <- Sys.time()
    ctx$ocr_ms <- c(ctx$ocr_ms, 1000 * secs(t0))
    ctx$ocr
  }
  forget <- function(ctx) ctx$ocr_t <- NULL
  seen <- function(ctx, text, regex = FALSE)
    nrow(rpa_find_text(text, regex = regex, all = TRUE, words = screen(ctx))) > 0L
  labels <- list(open = c("Patient", "MRN", "Date of birth", "Cardiologist"),
                 `tab Procedure` = c("Contrast volume", "Access site", "Fluoroscopy time"),
                 `tab Haemodynamics` = c("LVEF", "Aortic pressure", "LVEDP", "Cardiac output"),
                 `tab Medications` = c("Medication 1", "Allergy status"))

  edit <- function(w, name) rpa_wait_find(w, name = named(name), control_type = "Edit", regex = TRUE, timeout = 5)
  button <- function(w, name) rpa_find(w, name = named(name), control_type = "Button", regex = TRUE)
  # Click into the box, select what is there and type over it. Ctrl+A would select every
  # record in Access, so select the line with End, Shift+Home.
  fill <- function(e, text, secret = FALSE) {
    rpa_click(e, method = "mouse")
    rpa_key_chord("end")
    rpa_key_chord(c("shift", "home"))
    rpa_type(e, text, mode = "unicode", secret = secret)
  }
  home_box <- function(ctx) find_ctl(ctx$main, "Procedure no.", "Edit")
  on_home <- function(ctx) on_screen(home_box(ctx)) && is.null(page(ctx, "Summary"))

  list(
    access_path = "uia(mouse focus)+ocr(tab strip, record pages)",

    launch = function(ctx, root, direct) {
      db <- access_db(root)
      if (!file.exists(db)) {
        message("  building ", db)
        out <- system2("powershell.exe", c("-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                                           shQuote(normalizePath(file.path(root, "access", "build.ps1"), winslash = "\\"))),
                       stdout = TRUE, stderr = TRUE)
        if (!file.exists(db)) stop("access/build.ps1 did not build the database: ", paste(out, collapse = " "), call. = FALSE)
      }
      o <- ctx$opts
      opts <- paste(c(sprintf("chaos=%s", format(o$chaos)), if (!is.na(o$seed)) sprintf("seed=%s", o$seed),
                      if (isTRUE(o$fast)) "fast"), collapse = ";")
      # Start-Process gives the PID back; the database and its options go to MSACCESS.EXE as
      # a user's shortcut would pass them.
      cmd <- sprintf("$p = Start-Process -FilePath '%s' -ArgumentList '\"%s\"','/cmd','%s' -PassThru; $p.Id",
                     normalizePath(access_exe(), winslash = "\\"), normalizePath(db, winslash = "\\"), opts)
      ctx$launched <- Sys.time()
      out <- system2("powershell.exe", c("-NoProfile", "-Command", shQuote(cmd)), stdout = TRUE, stderr = TRUE)
      ctx$pid <- as.integer(utils::tail(grep("^[0-9]+$", trimws(out), value = TRUE), 1))
      if (!length(ctx$pid) || is.na(ctx$pid)) stop("Access did not start: ", paste(out, collapse = " "), call. = FALSE)
    },

    login = function(ctx) {
      w <- rpa_wait_window(cis_signin, pid = ctx$pid, timeout = 40)
      ctx$main <- rpa_window(cis_titles[["access"]], pid = ctx$pid)
      ctx$on_fail <- function(ctx, label)
        cis_evidence(ctx, label, tryCatch(rpa_ocr(ctx$main, scale = 2), error = function(e) NULL))
      # The record pages are read by OCR of the screen, so Access must be in front.
      rpa_window_focus(ctx$main)
      cis_step(ctx, "login", function() {
        u <- edit(w, "User ID")
        fill(u, "cardio1")
        if (!identical(rpa_get_value(u), "cardio1"))
          stop(sprintf("User ID reads '%s' after typing", rpa_get_value(u)), call. = FALSE)
        fill(edit(w, "Password"), cis_password(), secret = TRUE)
        rpa_click(button(w, "Log in"), method = "mouse")
      }, function() on_screen(home_box(ctx)), timeout = 30, retries = 1L)
    },

    search = function(ctx, proc_no) {
      m <- ctx$main
      cis_step(ctx, "search", function() {
        e <- home_box(ctx)
        fill(e, proc_no)
        if (!identical(rpa_get_value(e), proc_no))
          stop(sprintf("Procedure no. reads '%s' after typing", rpa_get_value(e)), call. = FALSE)
        rpa_click(button(m, "Search"), method = "mouse")
      }, function() ctx$not_found ||
        !is.null(find_ctl(m, proc_no, "ListItem")))
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "open", function() {
        rpa_select(rpa_find(m, name = named(ctx$proc), control_type = "ListItem", regex = TRUE),
                   method = "pattern")
        rpa_click(rpa_wait_until_enabled(button(m, "Open"), timeout = 5), method = "mouse")
      }, function() {
        b <- try_find(m, name = paste0("^", ctx$proc, " "), control_type = "Text", regex = TRUE)
        p <- page(ctx, "Summary")
        if (is.null(b) || is.null(p)) return(FALSE)
        ctx$page_el <- p
        TRUE
      })
    },

    tab = function(ctx, t) {
      m <- ctx$main
      cis_step(ctx, paste("tab", t), function() {
        r <- info(tab_ctl(ctx))
        # The captions strip: the top of the tab control, above the page (about 27 px).
        strip <- c(r$left, r$top, r$right - r$left, 30)
        rpa_click_text(t, timeout = 3, region = strip)
      }, function() {
        if (!identical(rpa_get_value(tab_ctl(ctx)), t)) return(FALSE)
        p <- page(ctx, t)
        if (is.null(p)) return(FALSE)
        ctx$page_el <- p
        forget(ctx)
        if (t == "Reports") return(on_screen(find_ctl(m, "Catheterisation report", "ListItem")))
        TRUE
      }, timeout = 6)
    },

    export = function(ctx) {
      cis_step(ctx, "export", function() {
        rpa_click(button(ctx$main, "Export PDF"), method = "mouse")
      }, function() !is.null(tryCatch(rpa_window("Save report as", class_name = "#32770", pid = ctx$pid),
                                      error = function(e) NULL)), timeout = 8)
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        rpa_click(button(ctx$main, "Home"), method = "mouse")
      }, function() on_home(ctx))
    },

    verify = function(ctx, step) {
      if (!step %in% names(labels)) return(invisible(TRUE))
      ocr_verify(ctx, step, record(ctx), labels[[step]], seen, screen, forget)
    },

    # Close Access through its window; the runner kills the process only if that fails.
    quit = function(ctx) {
      if (is.null(ctx$main)) return(invisible(FALSE))
      try(rpa_window_close(ctx$main), silent = TRUE)
      tryCatch(rpa_wait_for(function() !ctx$pid %in% rpa_windows()$pid, timeout = 15, label = "Access to close"),
               error = function(e) NULL)
    }
  )
}
