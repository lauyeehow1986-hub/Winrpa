# CardioSys twinBASIC: a VB6-style app (ThunderRT6 forms, 32-bit) built with twinBASIC.
#
# VB6 forms have no UI Automation provider of their own; UIA sees them through its MSAA/Win32
# proxy, which only knows controls that own a window:
#   - the TextBoxes (ThunderRT6TextBox Edits, nameless), the CommandButtons, the ListBox and the
#     form's Win32 menu bar (an HMENU: File / Actions MenuItems, with their item names);
#   - nothing that is windowless: every Label and Shape. On this app that is all the text a
#     user reads: the sign-in captions, the results grid (a FlexGrid-style grid of Labels on a
#     Shape), the record page's tabs (Labels), the field names and values, and the status bar.
# So this adapter acts on the windowed controls through UIA and on the Labels by OCR and the
# mouse (F-pass). Every step is checked by what OCR reads back on the window:
#   - search: the status line reads "1 procedure found" and the grid row holds the number;
#   - open: the grid row is clicked by its OCR'd number, Open (UIA) must turn enabled, and the
#     record page must show the tabs and the patient's own values (ad$verify);
#   - tabs: the tab Label is clicked by its word and the tab's field names must read;
#   - message boxes are MessageBoxW (#32770) and Save As is GetSaveFileNameW: shared code.

twinbasic_exe <- function(root) file.path(root, "twinbasic", "build", "Build", "CardioSysTB_win32.exe")

twinbasic_adapter <- function(root) {
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character", encoding = "UTF-8")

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
  button <- function(w, name) rpa_find(w, name = name, control_type = "Button", exact = TRUE)
  # Type into a windowed TextBox and read it back through UIA's Value.
  fill <- function(e, text) {
    rpa_type(e, text)
    got <- rpa_get_value(e)
    if (!identical(got, text)) stop(sprintf("typed '%s' but the box reads back '%s'", text, got), call. = FALSE)
  }

  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]
  # The window's OCR also reads a message box that is over it, and "No procedure found for X."
  # contains "procedure found": the status line is "1 procedure found. Select it, then Open.".
  found <- function(ctx) seen(ctx, "procedure found") && !seen(ctx, "No procedure")
  on_home <- function(ctx) seen(ctx, "Procedure search") && !seen(ctx, "Haemodynamics")
  on_record <- function(ctx) seen(ctx, "Haemodynamics") && !seen(ctx, "Procedure search")
  proof <- c(Summary = "Date of birth", Procedure = "Cardiologist", Haemodynamics = "Cardiac output",
             Medications = "Medication(?!s)", Reports = "Documents")

  list(
    access_path = "uia(windowed)+ocr(windowless labels)",

    login = function(ctx) {
      ctx$on_fail <- function(ctx, label) cis_evidence(ctx, label, screen(ctx, max_age = 0))
      w <- rpa_wait_window(cis_signin, timeout = 30)
      ctx$signin <- w
      ctx$pid <- info(w)$pid
      cis_check_sandbox(ctx$pid)
      cis_close_explorer(ctx)
      rpa_window_focus(w)
      # The captions are Labels: OCR must read them before the boxes beside them are trusted.
      wait_word(ctx, "User ID", timeout = 15)
      wait_word(ctx, "Password")
      # UIA lists a VB6 form's controls in reverse z-order: take the Edits top to bottom.
      eds <- by_top(rpa_find_all(w, control_type = "Edit"))
      if (length(eds) != 2L) stop(sprintf("expected 2 Edits on the sign-in form, found %d", length(eds)), call. = FALSE)
      fill(eds[[1]], "cardio1")
      rpa_type(eds[[2]], cis_password(), secret = TRUE)
      rpa_click(button(w, "Log in"), method = "mouse")
      cis_until(ctx, function() {
        m <- tryCatch(rpa_window(cis_titles[[ctx$app]], pid = ctx$pid), error = function(e) NULL)
        if (!is.null(m) && on_screen(m)) ctx$main <- m
        !is.null(ctx$main) && seen(ctx, "Procedure search")
      }, timeout = 40, label = "main window after splash")
    },

    search = function(ctx, proc_no) {
      m <- ctx$main
      cis_step(ctx, "search", function() {
        fill(rpa_find(m, control_type = "Edit"), proc_no)
        rpa_click(button(m, "Search"), method = "mouse")
        forget(ctx)
      }, function() {
        if (ctx$not_found) return(TRUE)
        # The status says one was found, and the grid row (below the box) holds the number.
        found(ctx) && nrow(find(ctx, proc_no)) >= 2L
      })
      !ctx$not_found
    },

    open = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "open", function() {
        if (!on_home(ctx)) stop("not on the search page", call. = FALSE)
        # The lowest match is the grid row (the box above it holds the number too).
        hit <- wait_word(ctx, ctx$proc)
        hit <- hit[which.max(hit$center_y), ]
        click_at(hit$center_x, hit$center_y)
        forget(ctx)
        # Selecting the row is what enables Open: UIA reads that back.
        btn <- rpa_wait_until_enabled(button(m, "Open"), timeout = 3)
        rpa_click(btn, method = "mouse")
        forget(ctx)
      }, function() on_record(ctx))
    },

    tab = function(ctx, t) {
      cis_step(ctx, paste("tab", t), function() {
        # The tab row: the words on the row that starts with "Summary" (the header above it can
        # hold a procedure name, the page below it the same field names).
        row <- wait_word(ctx, "Summary")
        row <- row[which.min(row$center_y), ]
        hit <- find(ctx, t)
        hit <- hit[abs(hit$center_y - row$center_y) < row$height, , drop = FALSE]
        if (!nrow(hit)) stop(sprintf("tab '%s' not read on the tab row", t), call. = FALSE)
        click_at(hit$center_x[1], hit$center_y[1])
        forget(ctx)
      }, function() seen(ctx, proof[[t]], regex = TRUE), timeout = 6)
    },

    export = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "export", function() {
        # A VB6 menu is a plain HMENU with named items: UIA finds and clicks both.
        rpa_click(rpa_find(m, name = "Actions", control_type = "MenuItem", exact = TRUE), method = "mouse")
        item <- rpa_wait_find(m, name = "Export PDF...", control_type = "MenuItem", exact = TRUE, timeout = 5)
        rpa_click(item, method = "mouse")
      }, function() !is.null(save_as_window(ctx$pid)), timeout = 8)
    },

    home = function(ctx) {
      m <- ctx$main
      cis_step(ctx, "home", function() {
        rpa_click(button(m, "Home"), method = "mouse")
        forget(ctx)
      }, function() on_home(ctx))
    },

    # F-pass: what OCR reads on the Labels must be the record the robot asked for.
    verify = function(ctx, step) {
      labels <- switch(step,
        open = c("Patient", "MRN", "Date of birth", "Sex", "Report"),
        `tab Procedure` = c("Procedure", "Date", "Cardiologist", "Access site"),
        `tab Haemodynamics` = c("LVEF", "Aortic pressure", "LVEDP", "Cardiac output"),
        `tab Medications` = "Medication",
        `tab Reports` = c("Documents", "Export PDF"),
        NULL)
      # The documents ListBox is a window, so UIA reads its items: the first is this record's.
      doc <- paste0(ctx$proc, "_cath_report.pdf")
      if (identical(step, "tab Reports") &&
          is.null(try_find(ctx$main, name = doc, control_type = "ListItem", exact = FALSE)))
        stop(sprintf("Reports: the documents list has no '%s' item", doc), call. = FALSE)
      ocr_verify(ctx, step, record(ctx), labels, seen, screen, forget)
    }
  )
}
