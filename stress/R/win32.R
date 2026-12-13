# CardioSys Win32: every control has a window handle and a control id, so UIA sees it all.
# The traps here are behavioural: SendMessage-based patterns block while a message box is up,
# and the dialogs are owned windows rather than desktop children.

win32_adapter <- function() list(
  login = function(ctx) cis_login_native(ctx),

  search = function(ctx, proc_no) {
    m <- ctx$main
    cis_step(ctx, "search", function() {
      rpa_type(rpa_wait_find(m, automation_id = "201", control_type = "Edit", timeout = 5), proc_no)
      rpa_click(rpa_find(m, name = "Search", control_type = "Button", exact = TRUE), method = "mouse")
    }, function() ctx$not_found || !is.null(try_find(m, name = proc_no, control_type = "ListItem", exact = TRUE)))
    !ctx$not_found
  },

  open = function(ctx) {
    m <- ctx$main
    cis_step(ctx, "open", function() {
      rpa_click(rpa_find(m, name = ctx$proc, control_type = "ListItem", exact = TRUE))
      btn <- rpa_wait_until_enabled(rpa_find(m, name = "Open", control_type = "Button", exact = TRUE), timeout = 5)
      rpa_click(btn, method = "mouse")
    }, function() on_screen(rpa_find(m, name = "Summary", control_type = "TabItem", exact = TRUE)))
  },

  tab = function(ctx, t) {
    m <- ctx$main
    cis_step(ctx, paste("tab", t), function() {
      rpa_select(rpa_wait_find(m, name = t, control_type = "TabItem", exact = TRUE, timeout = 5))
    }, function() {
      if (t != "Reports") return(TRUE)
      on_screen(rpa_find(m, name = "Catheterisation report", control_type = "ListItem", exact = TRUE))
    }, timeout = 4)
  },

  export = function(ctx) {
    m <- ctx$main
    cis_step(ctx, "export", function() {
      rpa_click(rpa_find(m, name = "Export PDF", exact = TRUE), method = "mouse")
    }, function() !is.null(tryCatch(rpa_window("Save report as", class_name = "#32770", pid = ctx$pid),
                                    error = function(e) NULL)), timeout = 8)
  },

  home = function(ctx) {
    m <- ctx$main
    cis_step(ctx, "home", function() {
      rpa_click(rpa_find(m, name = "⌂ Home", exact = TRUE), method = "mouse")
    }, function() on_screen(rpa_find(m, automation_id = "201", control_type = "Edit")) &&
      !on_screen(try_find(m, name = "Summary", control_type = "TabItem", exact = TRUE)))
  }
)

# The 50,000-row builds: an owner-data ListView, which holds no items and asks the app for each
# visible cell. UIA still makes one element per row, so a search of the window that has to pass
# the list takes 45 s (or exceeds UIA's timeout on the 32-bit build). Two things avoid that:
# the list is read and driven with its own messages (rpa_listview_*), and Home's other controls
# are found with max_depth = 1. `drawn`: the app paints the cells and gives the list no text, so
# the row is chosen by the number in the status bar and checked by OCR before it is opened.
win32_50k_adapter <- function(root, drawn = FALSE) {
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character", encoding = "UTF-8")
  ad <- win32_adapter()
  base <- ad
  top <- function(m, ...) rpa_find(m, ..., max_depth = 1L)
  status <- function(m) info(top(m, automation_id = "210"))$name
  grid <- function(m) top(m, automation_id = "204")
  bump <- function(ctx, key) ctx$wk[[key]] <- (ctx$wk[[key]] %||% 0L) + 1L
  region <- function(r) c(r[["left"]], r[["top"]], r[["right"]] - r[["left"]], r[["bottom"]] - r[["top"]])
  # OCR confuses O/0 and I/l/1: compare with each set folded together, spaces and marks dropped.
  fold <- function(x) chartr("OIL", "011", gsub("[^A-Z0-9]", "", toupper(x)))

  # The status dot is only pixels: green (signed) or amber (draft) in the middle of its cell.
  dot <- function(g, row) {
    r <- rpa_listview_rect(g, row, "Status")
    f <- rpa_screenshot(region = region(r))
    on.exit(unlink(f))
    b <- as.integer(readBin(f, "raw", file.size(f)))
    u32 <- function(at) sum(b[at + 1:4] * 256^(0:3))
    off <- u32(10); w <- u32(18); h <- u32(22)
    if (h > 2^31) h <- 2^32 - h
    stride <- ceiling(w * 3 / 4) * 4
    px <- matrix(b[off + 1 + outer((seq_len(w) - 1) * 3, (seq_len(h) - 1) * stride, "+")], w)
    gr <- matrix(b[off + 2 + outer((seq_len(w) - 1) * 3, (seq_len(h) - 1) * stride, "+")], w)
    rd <- matrix(b[off + 3 + outer((seq_len(w) - 1) * 3, (seq_len(h) - 1) * stride, "+")], w)
    green <- sum(abs(rd - 46) < 12 & abs(gr - 125) < 12 & abs(px - 50) < 12)
    amber <- sum(abs(rd - 230) < 12 & abs(gr - 145) < 12 & px < 12)
    if (green > amber && green > 20) "Y" else if (amber > 20) "N" else NA_character_
  }

  # The row really is this patient's: every cell against the test data, then the status dot.
  check_row <- function(ctx, g, row) {
    want <- procs[procs$proc_no == ctx$proc, ]
    cells <- unlist(want[c("proc_no", "mrn", "patient_name", "procedure", "proc_date", "cardiologist")])
    if (drawn) {
      t0 <- Sys.time()
      # The three that identify the record must read exactly; the others are only counted.
      # The engine drops or joins a digit now and then, and which one depends on the scale, so a
      # row that does not match is read once more at another scale.
      hit <- logical(length(cells))
      for (sc in c(2, 1.5)) {
        words <- rpa_ocr(region = region(rpa_listview_rect(g, row)), scale = sc)
        hit <- hit | vapply(fold(cells), grepl, logical(1), x = fold(paste(words$text, collapse = "")), fixed = TRUE)
        if (all(hit[1:3])) break
        bump(ctx, "second_reads")
      }
      ctx$ocr_ms <- c(ctx$ocr_ms, 1000 * secs(t0))
      ctx$label_words <- c(ctx$label_words, length(cells))
      ctx$label_hits <- c(ctx$label_hits, sum(hit))
      ctx$label_miss <- c(ctx$label_miss, unname(cells[!hit]))
      if (!all(hit[1:3])) {
        ev <- cis_evidence(ctx, "row", words)
        stop(sprintf("row %d reads '%s', not %s (see %s)", row, paste(words$text, collapse = " "),
                     paste(cells[1:3][!hit[1:3]], collapse = ", "), basename(ev[["dump"]])), call. = FALSE)
      }
    } else {
      got <- unlist(rpa_listview_read(g, rows = row, columns = 1:6))
      if (!identical(unname(got), unname(cells))) {
        stop(sprintf("row %d holds '%s', not '%s'", row, paste(got, collapse = "|"), paste(cells, collapse = "|")), call. = FALSE)
      }
    }
    d <- dot(g, row)
    if (!identical(d, if (identical(want$signed, "Y")) "Y" else "N")) {
      stop(sprintf("status dot of %s reads %s, the record says signed = %s", ctx$proc, d, want$signed), call. = FALSE)
    }
    bump(ctx, "rows_checked")
  }

  ad$login <- function(ctx) {
    ctx$wk <- new.env()
    cis_login_native(ctx)
    g <- grid(ctx$main)
    i <- rpa_listview_info(g)
    t0 <- Sys.time()
    x <- withCallingHandlers(rpa_listview_read(g), winrpa_listview_blank = function(w) {
      ctx$wk$blank <- TRUE
      invokeRestart("muffleWarning")
    })
    ctx$wk$read <- sprintf("read %d rows x %d columns in %.1f s from a %d-bit app; %d CP-2026 rows, %d duplicates%s",
                           nrow(x), ncol(x), secs(t0), i$bits, sum(startsWith(x[[1]], "CP-2026-")),
                           if (drawn) 0L else sum(duplicated(x[[1]])), if (isTRUE(ctx$wk$blank)) "; every cell blank (warned)" else "")
    cat("  ", ctx$wk$read, "\n", sep = "")
  }

  ad$search <- function(ctx, proc_no) {
    m <- ctx$main
    cis_step(ctx, "search", function() {
      rpa_type(top(m, automation_id = "201"), proc_no)
      rpa_click(top(m, name = "Search", control_type = "Button", exact = TRUE), method = "mouse")
    }, function() ctx$not_found || startsWith(status(m), "Found at row "))
    if (!ctx$not_found) ctx$wk$row <- as.integer(sub("^Found at row ([0-9]+)\\..*", "\\1", status(m)))
    !ctx$not_found
  }

  ad$open <- function(ctx) {
    m <- ctx$main
    cis_step(ctx, "open", function() {
      g <- grid(m)
      row <- ctx$wk$row
      if (!drawn) {
        t0 <- Sys.time()
        hit <- rpa_listview_find(g, ctx$proc)
        ctx$wk$find_ms <- c(ctx$wk$find_ms, 1000 * secs(t0))
        if (!identical(hit, row)) stop(sprintf("rpa_listview_find says row %s, the app says %d", hit, row), call. = FALSE)
        # A row number that has gone stale must be refused, not selected.
        r <- tryCatch({ rpa_listview_select(g, row + 1L, expect = ctx$proc); "selected" },
                      winrpa_stale_element = function(e) "refused")
        bump(ctx, paste0("stale_", r))
      }
      rpa_listview_select(g, row, expect = if (!drawn) ctx$proc)
      want <- if (drawn) sprintf("Selected row %d.", row) else sprintf("Selected %s.", ctx$proc)
      rpa_wait_for(function() identical(status(m), want), timeout = 3, label = want)
      check_row(ctx, g, row)
      rpa_click(rpa_wait_until_enabled(top(m, name = "Open", control_type = "Button", exact = TRUE), timeout = 5), method = "mouse")
    }, function() on_screen(rpa_find(m, name = "Summary", control_type = "TabItem", exact = TRUE, max_depth = 2L)))
  }

  ad$home <- function(ctx) {
    m <- ctx$main
    cis_step(ctx, "home", function() {
      # Two bounded steps: a search of the whole window would walk all 50,000 rows.
      rpa_click(rpa_find(top(m, control_type = "ToolBar"), name = "⌂ Home", exact = TRUE), method = "mouse")
    }, function() on_screen(top(m, automation_id = "201")) && on_screen(grid(m)))
  }

  ad$access_path <- if (drawn) "lvm+ocr" else "lvm"
  ad$report <- function(ctx) {
    wk <- ctx$wk
    if (is.null(wk)) return(invisible())
    g <- function(k) wk[[k]] %||% 0L
    out <- c(wk$read, sprintf("rows checked cell by cell %d; stale row numbers refused %d, selected %d%s",
                              g("rows_checked"), g("stale_refused"), g("stale_selected"),
                              if (length(wk$find_ms)) sprintf("; find p95 %.0f ms", stats::quantile(wk$find_ms, 0.95))
                              else sprintf("; rows read at a second scale %d", g("second_reads"))))
    cat(paste0("  ", out, "\n"), sep = "")
    writeLines(out, file.path(ctx$out_dir, "worklist.txt"))
  }
  ad
}
