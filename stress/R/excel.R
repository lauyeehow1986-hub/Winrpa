# CardioSys as an Excel workbook (stress/excel/CardioSys.xlsx, built by make_workbook.ps1), driven
# in an Excel instance of the runner's own (EXCEL.EXE /x) in two ways:
#
#   excel-ui   what a user does: the Name Box to go to the Procedure no. cell and to the record's
#              row in the 3000-row table (the grid only has the cells in view, so a far row
#              exists in UIA only once Excel has scrolled to it), the column's AutoFilter
#              dropdown (a NetUI popup with a search box), the sheet tabs, and Backstage
#              (File > Export > Create PDF/XPS) with its "Publish as PDF or XPS" file dialog;
#   excel-com  the same flow through Excel's object model (stress/excel/com_helper.ps1, a
#              PowerShell process attached to this workbook): ProcNo set, the table filtered,
#              sheets activated and Worksheet.ExportAsFixedFormat.
#
# Both twins read the result through UIA and check it against the object model and the data:
#   - each cell the record shows (DataItem values) against procedures.csv and the cell's Text in COM;
#   - Excel's UIA custom properties (rpa_excel_property()): CellFormula against Range.Formula,
#     and, with the table filtered, TableFullRowCount and TableFullRowPosition against
#     ListRows.Count and the row MATCH finds;
#   - the saved PDF's text (pdftools) must name the procedure. Excel keeps no event log, so the
#     adapter writes the "saved" event itself, from the PDF's text, not from what it typed.
# Chaos: Excel shows no warnings of its own, so --chaos is the chance that, before a step, the
# window is disturbed through COM (another sheet activated, the grid scrolled far down, a random
# cell selected). Each one is logged as a "chaos" event and counted in the report.

excel_adapter <- function(root, mode = c("ui", "com")) {
  mode <- match.arg(mode)
  ui <- mode == "ui"
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")
  excel_exe <- Sys.getenv("CIS_EXCEL", "C:/Program Files/Microsoft Office/Root/Office16/EXCEL.EXE")
  log_file <- file.path(Sys.getenv("TEMP"), "cardiosys", "excel-events.jsonl")
  publish_title <- "Publish as PDF or XPS"
  # The record's cells on each sheet (column B from row 3) and the procedures.csv column each shows.
  sheet_fields <- list(
    Procedure = c("proc_no", "mrn", "patient_name", "dob", "sex", "procedure", "proc_date", "cardiologist"),
    Haemodynamics = c("proc_no", "lvef", "ao_pressure", "lv_edp", "cardiac_output"),
    Medications = c("proc_no", "medications"),
    Reports = c("proc_no", "mrn", "patient_name", "dob", "procedure", "proc_date", "cardiologist", "lvef",
                "ao_pressure", "lv_edp", "cardiac_output", "medications", "missing_field", "signed"))
  home_fields <- c(B8 = "mrn", B9 = "patient_name", B10 = "procedure", B11 = "proc_date", B12 = "cardiologist")

  # ---- the event log (written by the adapter: Excel keeps none)
  log_event <- function(event, ...) {
    dir.create(dirname(log_file), recursive = TRUE, showWarnings = FALSE)
    kv <- list(...)
    esc <- function(x) gsub('(["\\\\])', "\\\\\\1", as.character(x))
    body <- paste(sprintf('"%s":"%s"', names(kv), vapply(kv, esc, "")), collapse = ",")
    ts <- format(Sys.time(), "%Y-%m-%dT%H:%M:%OS3Z", tz = "UTC")
    cat(sprintf('{"ts":"%s","event":"%s"%s}\n', ts, event, if (nzchar(body)) paste0(",", body) else ""),
        file = log_file, append = TRUE)
  }

  # ---- the COM helper: one line in, one JSON line out
  com <- function(ctx, ..., timeout = 30) {
    cmd <- c(...)
    p <- ctx$com
    if (is.null(p) || !p$is_alive()) stop("the Excel COM helper is not running", call. = FALSE)
    p$write_input(paste0(paste(cmd, collapse = "\t"), "\n"))
    t0 <- Sys.time()
    repeat {
      p$poll_io(200)
      ln <- p$read_output_lines(n = 1)
      if (length(ln) && nzchar(ln)) break
      if (!p$is_alive()) stop("the Excel COM helper exited: ", paste(p$read_all_error_lines(), collapse = " "), call. = FALSE)
      if (secs(t0) > timeout) stop(sprintf("the COM helper did not answer '%s' in %.0f s", cmd[1], timeout), call. = FALSE)
    }
    r <- jsonlite::fromJSON(ln, simplifyVector = TRUE)
    if (!isTRUE(r$ok)) stop(sprintf("COM %s: %s", cmd[1], r$error), call. = FALSE)
    ctx$com_calls <- (ctx$com_calls %||% 0L) + 1L
    r$value
  }

  # ---- UIA
  focus <- function(ctx) tryCatch(rpa_window_focus(ctx$main), error = function(e) NULL)
  grid <- function(ctx) rpa_find(ctx$main, automation_id = "Grid", control_type = "DataGrid")
  sheet_pane <- function(ctx, sheet) try_find(ctx$main, automation_id = sheet, control_type = "Pane", name = paste("Sheet", sheet))
  name_box <- function(ctx) rpa_find(ctx$main, name = "Name Box", automation_id = "1001", control_type = "Edit")
  backstage <- function(ctx) try_find(ctx$main, automation_id = "BackstageView")
  publish_open <- function(ctx) {
    w <- rpa_windows()
    any(w$pid == ctx$pid & w$class_name == "#32770" & w$name == publish_title)
  }
  # Go to a reference (an address, "Sheet!A1" or a defined name) through the Name Box, reading the
  # typed text back before Enter.
  go <- function(ctx, ref) {
    focus(ctx)
    if (!isTRUE(com(ctx, "ready"))) rpa_key_chord("escape")
    nb <- name_box(ctx)
    rpa_click(nb, method = "mouse")
    rpa_type(nb, ref)
    got <- rpa_get_value(nb)
    if (!identical(got, ref)) stop(sprintf("read-back: the Name Box shows '%s', not '%s'", got, ref), call. = FALSE)
    rpa_key_chord("enter")
  }
  # A cell of the active sheet as UIA has it (NULL when it is out of view, so not in the tree).
  cell <- function(ctx, addr) try_find(grid(ctx), automation_id = addr, control_type = "DataItem")
  # Bring a cell into view: the Name Box (UI twin) or Application.Goto (COM twin), on the active sheet.
  reveal <- function(ctx, sheet, addr) {
    if (ui) go(ctx, paste0(sheet, "!", addr)) else com(ctx, "goto", sheet, addr)
    rpa_wait_for(function() if (!is.null(cell(ctx, addr))) TRUE else NULL, timeout = 5,
                 label = sprintf("cell %s in the grid", addr))
  }
  read_cells <- function(ctx, sheet, addrs) {
    vapply(addrs, function(a) {
      el <- cell(ctx, a)
      if (is.null(el)) { reveal(ctx, sheet, a); el <- cell(ctx, a) }
      v <- rpa_get_value(el)
      if (is.null(v) || is.na(v)) "" else v
    }, "")
  }
  active <- function(ctx) com(ctx, "active")

  record <- function(ctx) procs[procs$proc_no == ctx$proc, , drop = FALSE]

  # Evidence for a failed read-back: the window, and what UIA and COM said.
  evidence <- function(ctx, label, lines) {
    dir.create(ctx$log_dir, recursive = TRUE, showWarnings = FALSE)
    stem <- file.path(ctx$log_dir, sprintf("%s_%s_%s", ctx$proc, gsub("[^A-Za-z0-9]+", "_", label),
                                            format(Sys.time(), "%Y%m%d_%H%M%S")))
    writeLines(lines, paste0(stem, ".txt"), useBytes = TRUE)
    tryCatch(rpa_screenshot(ctx$main, path = paste0(stem, ".bmp")), error = function(e) NULL)
    paste0(stem, ".txt")
  }
  # UIA must equal the data and COM's Text for each cell; one formula per check must equal COM's.
  check_cells <- function(ctx, sheet, addrs, want, label) {
    got <- read_cells(ctx, sheet, addrs)
    txt <- unlist(com(ctx, c("text", sheet, addrs)))
    f_addr <- addrs[length(addrs)]
    f_uia <- rpa_excel_property(cell(ctx, f_addr) %||% { reveal(ctx, sheet, f_addr); cell(ctx, f_addr) }, "CellFormula")
    f_com <- com(ctx, "formula", sheet, f_addr)
    ctx$formula_checks <- (ctx$formula_checks %||% 0L) + 1L
    ctx$cells_read <- (ctx$cells_read %||% 0L) + length(addrs)
    bad <- which(got != want | txt != want)
    if (length(bad) || !identical(f_uia, f_com)) {
      f <- evidence(ctx, paste("verify", label), c(
        sprintf("%s %s on %s", ctx$proc, label, sheet),
        sprintf("%s: uia='%s' com='%s' want='%s'", addrs, got, txt, want),
        sprintf("formula %s: uia='%s' com='%s'", f_addr, f_uia, f_com)))
      stop(sprintf("read-back after %s: %s (saved to %s)", label,
                   if (length(bad)) sprintf("%s shows '%s', want '%s'", addrs[bad[1]], got[bad[1]], want[bad[1]])
                   else sprintf("CellFormula of %s differs from COM", f_addr), basename(f)), call. = FALSE)
    }
    invisible(TRUE)
  }

  # ---- chaos (environment, not the app): a disturbance before some steps
  chaos <- function(ctx, where) {
    p <- ctx$opts$chaos
    if (is.null(p) || is.na(p) || p <= 0 || stats::runif(1) >= p) return(invisible(FALSE))
    what <- sample(c("sheet", "scroll", "select"), 1)
    arg <- switch(what,
      sheet = sample(c("Home", "Procedure", "Haemodynamics", "Medications", "Reports", "Procedures"), 1),
      scroll = as.character(sample(200:2800, 1)),
      select = c(as.character(sample(2:400, 1)), as.character(sample(1:15, 1))))
    com(ctx, "chaos", what, arg)
    log_event("chaos", proc_no = ctx$proc, what = what, arg = paste(arg, collapse = ","), before = where)
    ctx$chaos_n <- c(ctx$chaos_n, stats::setNames(1L, what))
    invisible(TRUE)
  }

  # ---- the filter: UI through the column's dropdown, COM through Range.AutoFilter
  filter_ui <- function(ctx, proc) {
    go(ctx, "Procedures!A1")
    rpa_key_chord(c("alt", "down"))
    ed <- rpa_wait_find(ctx$main, name = "Type field name to search for", control_type = "Edit", timeout = 5)
    rpa_type(ed, proc)
    # The list shows the one match once the search has run.
    rpa_wait_find(ctx$main, name = proc, control_type = "CheckBox", exact = TRUE, timeout = 5)
    rpa_key_chord("enter")
  }
  unfilter_ui <- function(ctx) {
    go(ctx, "Procedures!A1")
    rpa_key_chord(c("alt", "down"))
    it <- rpa_wait_find(ctx$main, name = 'Clear Filter From "proc_no"', control_type = "MenuItem", timeout = 5)
    rpa_click(it, method = "mouse")
  }

  list(
    access_path = if (ui) "uia+namebox+backstage (+com read-back)" else "com (+uia read-back)",

    launch = function(ctx, root, direct) {
      src <- file.path(root, "excel", "CardioSys.xlsx")
      if (!file.exists(src)) {
        message("  building ", src)
        system2("powershell.exe", c("-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                                    shQuote(normalizePath(file.path(root, "excel", "make_workbook.ps1"), winslash = "\\"))),
                stdout = TRUE, stderr = TRUE)
      }
      ctx$book <- normalizePath(file.path(ctx$out_dir, "CardioSys.xlsx"), winslash = "\\", mustWork = FALSE)
      if (!file.copy(src, ctx$book, overwrite = TRUE)) stop("could not copy the workbook to ", ctx$book, call. = FALSE)
      if (!is.na(ctx$opts$seed)) set.seed(ctx$opts$seed)
      ctx$launched <- Sys.time()
      # rpa_launch() quotes an exe path with spaces wrongly; Start-Process gives the PID back.
      cmd <- sprintf("$p = Start-Process -FilePath '%s' -ArgumentList '/x','\"%s\"' -PassThru; $p.Id",
                     normalizePath(excel_exe, winslash = "\\"), ctx$book)
      out <- system2("powershell.exe", c("-NoProfile", "-Command", shQuote(cmd)), stdout = TRUE, stderr = TRUE)
      ctx$pid <- as.integer(utils::tail(grep("^[0-9]+$", trimws(out), value = TRUE), 1))
      if (!length(ctx$pid) || is.na(ctx$pid)) stop("Excel did not start: ", paste(out, collapse = " "), call. = FALSE)
    },

    login = function(ctx) {
      ctx$main <- rpa_wait_window(paste(basename(ctx$book), "- Excel"), class_name = "XLMAIN", pid = ctx$pid, timeout = 60)
      cis_check_sandbox(ctx$pid)
      ctx$com <- processx::process$new("powershell.exe",
        c("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", normalizePath(file.path(root, "excel", "com_helper.ps1"), winslash = "\\")),
        stdin = "|", stdout = "|", stderr = "|")
      # The workbook registers in the Running Object Table a moment after the window shows.
      rpa_wait_for(function() {
        r <- tryCatch(com(ctx, "attach", ctx$book, ctx$pid), error = function(e) NULL)
        if (identical(as.integer(r), as.integer(ctx$pid))) TRUE else NULL
      }, timeout = 30, interval = 0.5, label = "the workbook in Excel's object model")
      t <- com(ctx, "table")
      ctx$table_rows <- as.integer(t$rows)
      log_event("start", pid = ctx$pid, build = paste0("excel-", mode), rows = ctx$table_rows,
                seed = ctx$opts$seed, chaos = ctx$opts$chaos)
      message(sprintf("  Excel pid %d; COM attached to %s (%d table rows)", ctx$pid, basename(ctx$book), ctx$table_rows))
      focus(ctx)
    },

    search = function(ctx, proc_no) {
      chaos(ctx, "search")
      status <- function() {
        h <- sheet_pane(ctx, "Home")
        if (is.null(h)) return("")
        el <- cell(ctx, "B6")
        if (is.null(el)) "" else rpa_get_value(el) %||% ""
      }
      cis_step(ctx, "search", function() {
        if (ui) {
          go(ctx, "ProcNo")
          rpa_wait_for(function() if (!is.null(sheet_pane(ctx, "Home"))) TRUE else NULL, timeout = 5, label = "the Home sheet")
          # Keystrokes into the ProcNo cell (the Formula Bar has no ValuePattern to read the
          # text back while it is typed, so the cell is read once Enter has committed it).
          b4 <- rpa_wait_for(function() cell(ctx, "B4"), timeout = 5, label = "the ProcNo cell")
          rpa_type(b4, proc_no, mode = "unicode")
          rpa_key_chord("enter")
          got <- tryCatch(rpa_wait_for(function() {
            v <- rpa_get_value(cell(ctx, "B4") %||% b4)
            if (identical(v, proc_no)) v else NULL
          }, timeout = 3, label = "the ProcNo cell to show the typed number"), error = function(e) NULL)
          if (is.null(got)) stop(sprintf("read-back: Home!B4 shows '%s', not '%s'",
                                         rpa_get_value(cell(ctx, "B4") %||% b4), proc_no), call. = FALSE)
        } else {
          com(ctx, "set", proc_no)
          com(ctx, "goto", "Home", "A1")   # Activate alone keeps a scrolled-away grid scrolled away
        }
      }, function() {
        s <- status()
        identical(s, "Found") || identical(s, paste("No procedure found:", proc_no))
      })
      s <- status()
      # The status cell must agree with COM, and with the data.
      s_com <- com(ctx, "text", "Home", "B6")
      expect <- if (proc_no %in% procs$proc_no) "Found" else paste("No procedure found:", proc_no)
      if (!identical(s, s_com) || !identical(s, expect))
        stop(sprintf("status: UIA '%s', COM '%s', expected '%s'", s, s_com, expect), call. = FALSE)
      if (startsWith(s, "No procedure found")) {
        cis_note_dialog(ctx, "status", s, "-")
        ctx$not_found <- TRUE
      }
      !ctx$not_found
    },

    # Go to the record's row in the table (unfiltered: the grid scrolls there), then filter the
    # table to it and check the filtered table's UIA properties against COM.
    open = function(ctx) {
      row <- NA_integer_
      cis_step(ctx, "open", function() {
        row <<- as.integer(com(ctx, "text", "Home", "B7")[[1]])
        if (is.na(row)) stop("Home!B7 holds no table row", call. = FALSE)
        if (ui) go(ctx, sprintf("Procedures!A%d", row)) else { com(ctx, "activate", "Procedures"); com(ctx, "goto", "Procedures", sprintf("A%d", row)) }
      }, function() {
        el <- cell(ctx, sprintf("A%d", row))
        !is.null(el) && identical(rpa_get_value(el), ctx$proc)
      })
      el <- cell(ctx, sprintf("A%d", row))
      pos <- rpa_excel_property(el, "TableFullRowPosition")
      if (!identical(as.integer(pos), row - 1L))
        stop(sprintf("TableFullRowPosition of A%d is %s, not %d", row, format(pos), row - 1L), call. = FALSE)
      cis_step(ctx, "filter", function() {
        if (ui) filter_ui(ctx, ctx$proc) else com(ctx, "filter", ctx$proc)
      }, function() {
        t <- com(ctx, "table")
        isTRUE(t$filtered) && t$visible == 1L
      })
      tb <- rpa_wait_find(grid(ctx), name = "Procedures", control_type = "Table", timeout = 5)
      n_uia <- rpa_excel_property(tb, "TableFullRowCount")
      gi <- rpa_grid_info(tb)
      el <- cell(ctx, sprintf("A%d", row)) %||% { reveal(ctx, "Procedures", sprintf("A%d", row)); cell(ctx, sprintf("A%d", row)) }
      pos <- rpa_excel_property(el, "TableFullRowPosition")
      inf <- rpa_excel_property(el, "InFilteredRange")
      ctx$table_checks <- (ctx$table_checks %||% 0L) + 1L
      if (!identical(as.integer(n_uia), ctx$table_rows + 1L) || gi$nrow != 2L ||
          !identical(as.integer(pos), row - 1L) || !isTRUE(inf)) {
        f <- evidence(ctx, "filter", sprintf("TableFullRowCount %s (COM rows %d + header); grid rows %d; A%d position %s, in filtered range %s",
                                             format(n_uia), ctx$table_rows, gi$nrow, row, format(pos), format(inf)))
        stop(sprintf("filtered table: TableFullRowCount %s, grid rows %d, row position %s (saved to %s)",
                     format(n_uia), gi$nrow, format(pos), basename(f)), call. = FALSE)
      }
    },

    tab = function(ctx, t) {
      chaos(ctx, paste("tab", t))
      cis_step(ctx, paste("tab", t), function() {
        if (ui) {
          focus(ctx)
          rpa_select(rpa_find(ctx$main, name = t, control_type = "TabItem", exact = TRUE))
        } else {
          com(ctx, "activate", t)
        }
      }, function() !is.null(sheet_pane(ctx, t)) && identical(active(ctx), t), timeout = 6)
    },

    export = function(ctx) {
      if (ui) {
        cis_step(ctx, "export", function() {
          focus(ctx)
          if (is.null(backstage(ctx))) rpa_click(rpa_find(ctx$main, automation_id = "FileTabButton"), method = "mouse")
          rpa_wait_find(ctx$main, automation_id = "BackstageView", timeout = 5)   # the pages are not under it in the tree
          rpa_click(rpa_wait_find(ctx$main, name = "Export", control_type = "ListItem", exact = TRUE, timeout = 5), method = "mouse")
          rpa_click(rpa_wait_find(ctx$main, name = "Create PDF/XPS Document", control_type = "TabItem", exact = TRUE, timeout = 5), method = "mouse")
          rpa_click(rpa_wait_find(ctx$main, name = "Create PDF/XPS", control_type = "Button", exact = TRUE, timeout = 5), method = "mouse")
        }, function() publish_open(ctx), timeout = 10)
      }
      # The COM twin exports in save_as.
    },

    save_as = function(ctx, target) {
      target <- normalizePath(target, winslash = "\\", mustWork = FALSE)
      before <- Sys.time()
      cis_step(ctx, "save", function() {
        if (ui) {
          dl <- rpa_wait_window(publish_title, class_name = "#32770", pid = ctx$pid, timeout = 10)
          ed <- rpa_wait_find(dl, automation_id = "1001", control_type = "Edit", timeout = 5)
          rpa_type(ed, target)
          got <- rpa_get_value(ed)
          if (!identical(got, target)) stop(sprintf("read-back: File name shows '%s'", got), call. = FALSE)
          rpa_click(rpa_find(dl, automation_id = "1", control_type = "Button"), method = "mouse")
        } else {
          com(ctx, "export", "Reports", target, timeout = 60)
        }
      }, function() {
        # The "Confirm Save As" replace prompt is answered by cis_until.
        file.exists(target) && file.mtime(target) >= before - 1 && !publish_open(ctx)
      }, timeout = 20)
      # Which record the PDF holds, from its own text.
      txt <- paste(pdftools::pdf_text(target), collapse = "\n")
      got <- unique(regmatches(txt, gregexpr("CP-\\d{4}-\\d{4}", txt))[[1]])
      ctx$pdf_checks <- (ctx$pdf_checks %||% 0L) + 1L
      if (length(got) != 1L || !identical(got, ctx$proc)) {
        log_event("pdf_mismatch", proc_no = ctx$proc, found = paste(got, collapse = ","))
        stop(sprintf("the PDF names %s, not %s", paste(got, collapse = ", "), ctx$proc), call. = FALSE)
      }
      r <- record(ctx)
      missing <- Filter(function(v) nzchar(v) && !grepl(v, txt, fixed = TRUE), c(r$patient_name, r$mrn, r$cardiologist))
      if (length(missing)) stop("the PDF lacks ", paste(missing, collapse = "; "), call. = FALSE)
      log_event("saved", proc_no = got, path = target, source = "pdf text")
    },

    home = function(ctx) {
      cis_step(ctx, "home", function() {
        if (ui) {
          focus(ctx)
          if (publish_open(ctx)) cis_cancel_save_as(ctx)
          if (!is.null(backstage(ctx))) { rpa_key_chord("escape"); Sys.sleep(0.3) }
          if (isTRUE(com(ctx, "table")$filtered)) unfilter_ui(ctx)
          go(ctx, "ProcNo")
          rpa_key_chord("delete")
        } else {
          com(ctx, "unfilter")
          com(ctx, "set", "")
          com(ctx, "goto", "Home", "A1")   # Activate alone keeps a scrolled-away grid scrolled away
        }
      }, function() {
        t <- com(ctx, "table")
        !isTRUE(t$filtered) && identical(com(ctx, "text", "Home", "B4")[[1]], "") &&
          !is.null(sheet_pane(ctx, "Home")) && is.null(backstage(ctx))
      })
    },

    verify = function(ctx, step) {
      r <- record(ctx)
      ctx$readbacks <- (ctx$readbacks %||% 0L) + 1L
      if (step == "search") {
        check_cells(ctx, "Home", names(home_fields), unname(unlist(r[home_fields])), step)
      } else if (startsWith(step, "tab ")) {
        s <- sub("^tab ", "", step)
        f <- sheet_fields[[s]]
        check_cells(ctx, s, sprintf("B%d", seq_along(f) + 2L), unname(unlist(r[f])), step)
      }
      invisible(TRUE)
    },

    # Close the workbook without saving and quit Excel, so it leaves no recovery files.
    quit = function(ctx) {
      if (!is.null(ctx$com) && ctx$com$is_alive()) {
        # A cell left in edit mode or an open dialog would block Close.
        if (!isTRUE(tryCatch(com(ctx, "ready"), error = function(e) FALSE)) && !is.null(ctx$main)) {
          focus(ctx)
          for (i in 1:3) rpa_key_chord("escape")
        }
        try(com(ctx, "close", timeout = 20), silent = TRUE)
        ctx$com$wait(5000)
        if (ctx$com$is_alive()) ctx$com$kill()
      }
      if (!is.na(ctx$pid)) for (i in 1:20) {
        if (!ctx$pid %in% rpa_processes()$pid) break
        Sys.sleep(0.25)
      }
    },

    report = function(ctx) {
      ch <- ctx$chaos_n
      cat(sprintf("  Excel %s twin: %d UIA read-backs (%d cells, %d CellFormula = Range.Formula), %d filtered-table checks, %d PDFs read; %d COM calls\n",
                  mode, ctx$readbacks %||% 0L, ctx$cells_read %||% 0L, ctx$formula_checks %||% 0L,
                  ctx$table_checks %||% 0L, ctx$pdf_checks %||% 0L, ctx$com_calls %||% 0L))
      cat(sprintf("  chaos (environment, through COM): %s\n",
                  if (length(ch)) paste(sprintf("%s %d", names(tapply(ch, names(ch), sum)), tapply(ch, names(ch), sum)), collapse = ", ") else "none"))
    }
  )
}
