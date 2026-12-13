# Mixed hosting (stress/mixed): one UI framework inside another, meeting at an HWND seam.
#
# wpfhost: CardioSys WPF with its worklist replaced by a WindowsFormsHost holding a WinForms
#   ComboBox (cardiologist), DateTimePicker (from date) and a 1,000-row DataGridView. The
#   filters decide which rows the grid shows, and a search selects nothing.
#   - The hosted controls sit three levels down (worklistHost > worklistPanel > the filter
#     bar's pane and the grid), each found with a max_depth = 1 step from the window.
#   - Searches scoped to the grid walk its rows. On .NET Framework 4.8, GetItem on that grid
#     ends the app (StackOverflowException); winrpa now fetches the cell through MSAA.
#   - The DateTimePicker answers a ValuePattern write with success and keeps its old date, so
#     the date is typed field by field (rpa_set_value() now warns about such controls).
#   - Its drop-down calendar is a top-level window of class "DropDown" owned by the host.
# formshost: CardioSys WinForms with its worklist replaced by an ElementHost holding a WPF
#   ToggleButton (cardiologist filter) that opens a fading WPF Popup with a ListBox, and a
#   virtualizing WPF DataGrid with all 10,000 rows. The popup is a top-level "Popup" window.
#
# Each procedure crosses the seam by keyboard, and every landing is checked with rpa_focused():
#   wpfhost:   procBox -Tab-> Search -Tab-> hosted ComboBox (WPF to WinForms), -Tab-> hosted
#              date; after the row is selected, hosted grid -Tab-> Open (WinForms to WPF).
#   formshost: procBox -Tab-> Search -Tab-> From date -Tab-> hosted filter (WinForms to WPF);
#              after the choice, hosted filter -Shift+Tab-> From date (WPF to WinForms).
# The filters are then checked against the app's own log: every search event carries the
# cardiologist (and, in wpfhost, the from date) the app applied.

mixed_adapter <- function(root, host = c("wpf", "forms")) {
  host <- match.arg(host)
  procs <- utils::read.csv(file.path(root, "data", "procedures.csv"), colClasses = "character")
  all_label <- "All cardiologists"
  top <- function(el, ...) rpa_find(el, ..., max_depth = 1)
  bump <- function(ctx, key, n = 1L) ctx$wk[[key]] <- (ctx$wk[[key]] %||% 0L) + n

  # The focused element, described for checks and messages.
  focus_desc <- function() {
    f <- tryCatch(rpa_focused(), error = function(e) NULL)
    if (is.null(f)) return(list(id = "", name = "", type = "", fw = ""))
    i <- info(f)
    list(id = i$automation_id, name = i$name, type = i$control_type, fw = i$framework_id %||% "")
  }
  # Press a key and prove where the focus went. `want` is a predicate on focus_desc().
  key_to <- function(ctx, keys, want, what, seam = FALSE) {
    rpa_key_chord(keys)
    ok <- tryCatch({
      rpa_wait_for(function() isTRUE(want(focus_desc())), timeout = 2, interval = 0.05, label = what)
      TRUE
    }, error = function(e) FALSE)
    if (!ok) {
      f <- focus_desc()
      stop(sprintf("%s did not reach %s; the focus is on %s '%s' (id '%s')", paste(keys, collapse = "+"),
                   what, f$type, f$name, f$id), call. = FALSE)
    }
    if (seam) bump(ctx, "crossings")
  }
  is_id <- function(id) function(f) identical(f$id, id)
  is_button <- function(name) function(f) identical(f$type, "Button") && identical(f$name, name)

  # What the runner set, noted right before each click on Search (so once per attempt): the app
  # logs one search event per click, and the report pairs them in order.
  ask <- function(ctx, proc, who, from) {
    ctx$wk$asked[[length(ctx$wk$asked) + 1L]] <- c(proc = proc, who = who, from = from)
  }
  cardiologist_of <- function(proc) {
    r <- procs$cardiologist[procs$proc_no == proc]
    if (length(r)) r else all_label
  }
  # A from date on or before the procedure's own date, so the filter keeps it; on or after
  # 2026-01-01 when possible, so most of the filler rows drop out.
  from_of <- function(proc) {
    d <- procs$proc_date[procs$proc_no == proc]
    if (!length(d)) return("2025-01-01")
    format(as.Date(d) - sample(0:40, 1), "%Y-%m-%d")
  }

  status_text <- function(ctx) {
    sb <- ctx$ui$sb
    t <- if (is.null(sb)) NULL else try_find(sb, control_type = "Text", max_depth = 1)
    if (is.null(t)) "" else info(t)$name
  }
  found_row <- function(ctx) {
    s <- status_text(ctx)
    if (!grepl("^Found at row \\d+", s)) return(NA_integer_)
    as.integer(sub("^Found at row (\\d+).*", "\\1", s))
  }
  # Select the row through the grid's own cell and prove it from the app's status text.
  select_row <- function(ctx, grid) {
    n <- found_row(ctx)
    if (is.na(n)) stop(sprintf("no row number in the status ('%s')", status_text(ctx)), call. = FALSE)
    cell <- rpa_grid_cell(grid, n, "Procedure no.")
    if (is.null(cell)) stop(sprintf("the grid has no cell for row %d", n), call. = FALSE)
    v <- rpa_get_value(cell)
    if (!nzchar(v %||% "")) v <- info(cell)$name
    if (!identical(v, ctx$proc)) stop(sprintf("row %d holds '%s', not %s", n, v, ctx$proc), call. = FALSE)
    g <- info(grid); i <- info(cell)
    if (i$top < g$top || i$bottom > g$bottom || i$bottom <= i$top) {
      ctx$wk$scroll_how <- c(ctx$wk$scroll_how, attr(rpa_scroll_into_view(cell), "scroll_method") %||% "?")
      rpa_wait_for(function() { i <- info(cell); i$top >= g$top && i$bottom <= g$bottom && i$bottom > i$top },
                   timeout = 3, interval = 0.05, label = "row scrolled into view")
    }
    rpa_click(cell, method = "mouse")
    want <- paste0("Selected ", ctx$proc, ".")
    rpa_wait_for(function() identical(status_text(ctx), want), timeout = 3, label = want)
    bump(ctx, if (n > 20) "far_rows" else "near_rows")
  }

  # ---- WPF host: WinForms filters and grid ----------------------------------------------------
  wpf_ui <- function(ctx) {
    m <- ctx$main
    ui <- list(sb = top(m, control_type = "StatusBar"), proc = top(m, control_type = "Edit"),
               search = top(m, name = "Search", control_type = "Button", exact = TRUE))
    ui$host <- top(m, automation_id = "worklistHost")
    ui$panel <- top(ui$host, automation_id = "worklistPanel")
    ui$grid <- top(ui$panel, automation_id = "worklistGrid")
    for (p in rpa_find_all(ui$panel, control_type = "Pane", max_depth = 1)) {
      if (!is.null(try_find(p, automation_id = "cardiologistBox", max_depth = 1))) ui$bar <- p
    }
    if (is.null(ui$bar)) stop("no filter bar under worklistPanel", call. = FALSE)
    ui$who <- top(ui$bar, automation_id = "cardiologistBox")
    ui$from <- top(ui$bar, automation_id = "fromDate")
    ui
  }
  combo_value <- function(cb) {
    v <- tryCatch(rpa_get_value(cb), error = function(e) "")
    if (nzchar(v %||% "")) v else info(cb)$name
  }
  # Open the hosted ComboBox with the mouse and click the item. The items are its own children.
  choose_combo <- function(ctx, want) {
    cb <- ctx$ui$who
    if (identical(combo_value(cb), want)) return(invisible())
    rpa_click(cb, method = "mouse")
    it <- rpa_wait_for(function() {
      e <- try_find(cb, name = want, control_type = "ListItem", exact = TRUE)
      if (!is.null(e) && on_screen(e)) e
    }, timeout = 3, interval = 0.05, label = paste("list item", want))
    rpa_click(it, method = "mouse")
    rpa_wait_for(function() identical(combo_value(cb), want), timeout = 3, label = paste("combo reads", want))
    bump(ctx, "combo_picks")
  }
  # The DateTimePicker: type the fields (year, month, day) and read it back. Every third search
  # also opens its calendar (Alt+Down, a top-level "DropDown" window) and closes it with Esc.
  type_date <- function(ctx, d) {
    dp <- ctx$ui$from
    if (identical(rpa_get_value(dp), d)) return(invisible())
    p <- strsplit(d, "-", fixed = TRUE)[[1]]
    # The control keeps the part edited last selected (the day, after one search), and the
    # keyboard has no "first part" key: Left and Right wrap. Click the year, at the left end.
    i <- info(dp)
    rpa_mouse_click(i$left + 14, (i$top + i$bottom) %/% 2)
    rpa_type(dp, p[1], mode = "unicode"); rpa_key_chord("right")
    rpa_type(dp, p[2], mode = "unicode"); rpa_key_chord("right")
    rpa_type(dp, p[3], mode = "unicode")
    rpa_wait_for(function() identical(rpa_get_value(dp), d), timeout = 2, interval = 0.05,
                 label = paste("from date reads", d))
    bump(ctx, "dates_typed")
  }
  calendar_once <- function(ctx) {
    dropdowns <- function() {
      w <- rpa_windows()
      sum(w$pid == ctx$pid & w$class_name %in% c("DropDown", "SysMonthCal32"))
    }
    rpa_key_chord(c("alt", "down"))
    rpa_wait_for(function() dropdowns() > 0, timeout = 3, interval = 0.05, label = "calendar drop-down")
    rpa_key_chord("escape")
    rpa_wait_for(function() dropdowns() == 0, timeout = 3, interval = 0.05, label = "calendar to close")
    bump(ctx, "calendars")
  }

  wpf_search <- function(ctx, proc_no) {
    ui <- ctx$ui
    who <- cardiologist_of(proc_no)
    from <- from_of(proc_no)
    cis_step(ctx, "search", function() {
      rpa_click(ui$proc, method = "mouse")
      rpa_type(ui$proc, proc_no)
      key_to(ctx, "tab", is_button("Search"), "the Search button")
      key_to(ctx, "tab", is_id("cardiologistBox"), "the hosted cardiologist box", seam = TRUE)
      choose_combo(ctx, who)
      key_to(ctx, "tab", is_id("fromDate"), "the hosted from date")
      if ((ctx$wk$n <- (ctx$wk$n %||% 0L) + 1L) %% 3L == 0L) calendar_once(ctx)
      type_date(ctx, from)
      ask(ctx, proc_no, who, from)
      rpa_click(ui$search, method = "mouse")
    }, function() ctx$not_found || !is.na(found_row(ctx)))
    !ctx$not_found
  }

  wpf_open <- function(ctx) {
    ui <- ctx$ui
    m <- ctx$main
    cis_step(ctx, "open", function() {
      select_row(ctx, ui$grid)
      key_to(ctx, "tab", is_button("Open"), "the Open button", seam = TRUE)
      rpa_key_chord("space")
    }, function() identical(status_text(ctx), paste0("Record open: ", ctx$proc)) &&
      on_screen(try_find(m, name = "Summary", control_type = "TabItem", exact = TRUE, max_depth = 2)))
  }

  # ---- WinForms host: WPF filter popup and grid -----------------------------------------------
  forms_ui <- function(ctx) {
    m <- ctx$main
    hv <- top(m, automation_id = "homeView")
    ui <- list(sb = top(m, control_type = "StatusBar"))
    for (p in rpa_find_all(hv, control_type = "Pane", max_depth = 1)) {
      id <- info(p)$automation_id
      if (identical(id, "worklistHost")) { ui$host <- p; next }
      if (identical(id, "homeView")) next
      if (is.null(ui$proc)) ui$proc <- try_find(p, automation_id = "procBox", max_depth = 1)
      if (is.null(ui$search)) ui$search <- try_find(p, automation_id = "searchButton", max_depth = 1)
      if (is.null(ui$open)) ui$open <- try_find(p, automation_id = "openButton", max_depth = 1)
    }
    if (is.null(ui$host) || is.null(ui$proc) || is.null(ui$search) || is.null(ui$open))
      stop("home view: host, procBox, searchButton or openButton missing", call. = FALSE)
    ui$filter <- rpa_find(ui$host, automation_id = "cardiologistFilter")
    ui$grid <- rpa_find(ui$host, automation_id = "worklistGrid")
    ui
  }
  popup_item <- function(ctx, name) {
    it <- try_find(ctx$main, name = name, control_type = "ListItem", exact = TRUE)
    if (!is.null(it) && on_screen(it)) it else NULL
  }
  popup_open <- function(ctx) {
    w <- rpa_windows()
    any(w$pid == ctx$pid & w$class_name == "Popup")
  }
  # Open the filter's popup (Space on even searches, the mouse on odd ones), click the
  # cardiologist, and read the button back.
  choose_popup <- function(ctx, want) {
    f <- ctx$ui$filter
    if (identical(info(f)$name, want)) return(invisible())
    if (ctx$wk$n %% 2L == 0L) rpa_key_chord("space") else rpa_click(f, method = "mouse")
    it <- rpa_wait_for(function() popup_item(ctx, want), timeout = 3, interval = 0.05, label = paste("popup item", want))
    Sys.sleep(0.3) # the popup fades in; a click before the fade ends falls through to the window below
    rpa_click(it, method = "mouse")
    rpa_wait_for(function() !popup_open(ctx) && identical(info(f)$name, want), timeout = 3,
                 label = paste("filter reads", want))
    bump(ctx, "popup_picks")
  }

  forms_search <- function(ctx, proc_no) {
    ui <- ctx$ui
    who <- cardiologist_of(proc_no)
    cis_step(ctx, "search", function() {
      ctx$wk$n <- (ctx$wk$n %||% 0L) + 1L
      pb <- ui$proc
      # A MaskedTextBox whose mask is full takes no keystrokes: clear it first.
      rpa_click(pb, method = "mouse")
      rpa_key_chord(c("ctrl", "a")); rpa_key_chord("delete")
      rpa_type(pb, proc_no, mode = "unicode")
      got <- rpa_get_value(pb)
      if (!identical(got, proc_no)) stop(sprintf("procBox reads '%s' after typing", got), call. = FALSE)
      key_to(ctx, "tab", is_id("searchButton"), "the Search button")
      key_to(ctx, "tab", is_id("fromDate"), "the From date")
      key_to(ctx, "tab", is_id("cardiologistFilter"), "the hosted filter", seam = TRUE)
      choose_popup(ctx, who)
      key_to(ctx, c("shift", "tab"), is_id("fromDate"), "the From date", seam = TRUE)
      ask(ctx, proc_no, who, NA)
      rpa_click(ui$search, method = "mouse")
    }, function() ctx$not_found || !is.na(found_row(ctx)))
    !ctx$not_found
  }

  forms_open <- function(ctx) {
    ui <- ctx$ui
    cis_step(ctx, "open", function() {
      select_row(ctx, ui$grid)
      rpa_click(rpa_wait_until_enabled(ui$open, timeout = 5), method = "mouse")
    }, function() {
      rv <- try_find(ctx$main, automation_id = "recordView", max_depth = 1)
      !is.null(rv) && on_screen(rv) &&
        grepl(ctx$proc, info(top(rv, automation_id = "recordHeader"))$name, fixed = TRUE)
    })
  }

  # ---- assemble ------------------------------------------------------------------------------
  ad <- if (host == "wpf") wpf_adapter() else winforms_adapter(root)
  ad$access_path <- if (host == "wpf") "uia across a WinForms seam; grid cells via msaa on net48" else
    "uia across a WPF seam; grid cells via GetItem"
  base_login <- ad$login
  ad$login <- function(ctx) {
    ctx$wk <- new.env()
    ctx$wk$started <- Sys.time()
    ctx$wk$asked <- list()
    base_login(ctx)
    t0 <- Sys.time()
    ctx$ui <- c(ctx$ui %||% list(), if (host == "wpf") wpf_ui(ctx) else forms_ui(ctx))
    cat(sprintf("  hosted controls looked up in %.1f s\n", secs(t0)))
  }
  ad$search <- if (host == "wpf") wpf_search else forms_search
  ad$open <- if (host == "wpf") wpf_open else forms_open
  if (host == "forms") ad$verify <- function(ctx, step) invisible(TRUE)

  ad$report <- function(ctx) {
    wk <- ctx$wk
    if (is.null(wk)) return(invisible())
    g <- function(k) wk[[k]] %||% 0L
    ev <- cis_events(ctx$kind, wk$started)
    se <- if (nrow(ev)) ev[ev$event == "search", , drop = FALSE] else ev
    asked <- if (length(wk$asked)) as.data.frame(do.call(rbind, wk$asked), stringsAsFactors = FALSE) else
      data.frame(proc = character(), who = character(), from = character())
    # Pair the runner's clicks on Search with the app's search events, in order. A click the
    # app never logged, or a search the runner never made, shows up as a count mismatch.
    bad <- 0L
    n <- min(nrow(asked), nrow(se))
    for (i in seq_len(n)) {
      s <- se[i, ]
      ok <- identical(s$proc_no, asked$proc[i]) && identical(s$cardiologist, asked$who[i]) &&
        (is.na(asked$from[i]) || identical(s$from, asked$from[i]))
      if (!ok) {
        bad <- bad + 1L
        message(sprintf("  search %d: app searched %s with %s / %s, runner set %s with %s / %s", i, s$proc_no,
                        s$cardiologist, s$from %||% "-", asked$proc[i], asked$who[i], asked$from[i]))
      }
    }
    bad <- bad + abs(nrow(asked) - nrow(se))
    out <- c(sprintf(paste("seam crossings by keyboard %d; hosted %s %d; %s; rows selected near the top %d,",
                           "further down %d (scrolled %d: %s)"),
                     g("crossings"), if (host == "wpf") "combo picks" else "popup picks",
                     g(if (host == "wpf") "combo_picks" else "popup_picks"),
                     if (host == "wpf") sprintf("dates typed %d, calendars opened %d", g("dates_typed"), g("calendars")) else
                       "no date filter",
                     g("near_rows"), g("far_rows"), length(wk$scroll_how),
                     paste(unique(wk$scroll_how %||% "none"), collapse = ", ")),
             sprintf("filters in the app's log: %d searches logged, %d clicks on Search, %d differ or are missing",
                     nrow(se), nrow(asked), bad))
    cat(paste0("  ", out, "\n"), sep = "")
    writeLines(out, file.path(ctx$out_dir, "seam.txt"))
  }
  ad
}
