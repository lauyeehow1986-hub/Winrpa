#' Read and Drive Win32 ListView Controls by Message
#'
#' @description
#' The classic Windows grid (`SysListView32`, also under WinForms `ListView`, Delphi `TListView`
#' and Lazarus) can hold tens of thousands of rows. UI Automation makes one element per row, so
#' walking a large list that way is slow, and an owner-data ("virtual") list may name nothing at
#' all. These functions ask the control itself with its `LVM_*` messages instead:
#'
#' - `rpa_listview_info()`: row count, column headings, selection and what is on show.
#' - `rpa_listview_read()`: cell text as a data.frame, whether or not the rows are on show.
#' - `rpa_listview_find()`: the row number holding a text.
#' - `rpa_listview_select()`: scrolls a row into view and selects it, without the mouse.
#' - `rpa_listview_rect()`: where a row or cell is on the screen.
#'
#' They work from 64-bit R on 32-bit apps, on lists behind other windows, and on apps that Windows
#' scales on a high-DPI screen.
#'
#' @details
#' The text comes from the control. A list that paints its own cells (custom draw or owner draw)
#' may give the control nothing: every cell then reads as `""`, and `rpa_listview_read()` warns
#' with class `winrpa_listview_blank`. Select the row, take its place with `rpa_listview_rect()`
#' and read it with [rpa_ocr()] instead.
#'
#' `rpa_listview_select()` raises the same "item changed" notification as a click. A few apps act
#' on the click itself; for those, click the middle of `rpa_listview_rect()` with
#' [rpa_mouse_click()].
#'
#' An app that runs as administrator refuses these messages unless R does too; the error has class
#' `winrpa_uipi`, see [rpa_integrity_level()]. Grids that only
#' look like a ListView (for example `TStringGrid`, `SysTreeView32` or a WPF `ListView`) are
#' refused with an error; use [rpa_read_table()] for those.
#'
#' @param target A `winrpa_element` for the list, or its window handle as a hexadecimal string.
#' @param rows Row numbers to read, from 1. `NULL` reads every row.
#' @param columns Columns to read, as numbers from 1 or as headings. `NULL` reads them all.
#' @param text Text to look for.
#' @param column Column to search or locate, as a number from 1 or a heading. For
#'   `rpa_listview_rect()`, `NULL` is the whole row.
#' @param start Row to start from.
#' @param partial `TRUE` also accepts a cell that only contains `text`. Case always matters.
#' @param row Row number, from 1.
#' @param expect Optional text the row must hold in its first column. When it holds something
#'   else (the list was sorted or refreshed after you found the row) nothing is selected and the
#'   error has class `winrpa_stale_element`.
#' @param scroll `TRUE` scrolls the row into view first.
#'
#' @return
#' `rpa_listview_info()`: a list with `rows`, `columns` (headings), `view`, `owner_data`,
#' `selected` (first selected row or `NA`), `selected_count`, `top` (first row on show),
#' `per_page`, `bits` (32 or 64, the app's) and `pid`.
#'
#' `rpa_listview_read()`: a data.frame of character columns, one row per entry of `rows`, with the
#' row numbers as row names.
#'
#' `rpa_listview_find()`: the row number, or `NA`.
#'
#' `rpa_listview_select()`: invisibly, the row number.
#'
#' `rpa_listview_rect()`: `c(left, top, right, bottom)` in screen pixels, cut to the part on show.
#' @name rpa_listview
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' win <- rpa_window("Worklist", regex = TRUE)
#' grid <- rpa_find(win, class_name = "SysListView32")
#' rpa_listview_info(grid)$rows
#' row <- rpa_listview_find(grid, "CP-2026-0003")
#' rpa_listview_read(grid, rows = row)
#' rpa_listview_select(grid, row, expect = "CP-2026-0003")
NULL

#' @rdname rpa_listview
#' @export
rpa_listview_info <- function(target) {
  check_bg_target(target)
  rpa_session_check(require_interactive = FALSE)
  listview_info(resolve_bg_hwnd(target)$hwnd)
}

listview_info <- function(hwnd) {
  info <- cpp_listview_info(hwnd)
  info$view <- c("icon", "report", "smallicon", "list", "tile")[info$view + 1L]
  info$selected <- if (info$selected < 0L) NA_integer_ else info$selected + 1L
  info$top <- info$top + 1L
  info
}

#' @rdname rpa_listview
#' @export
rpa_listview_read <- function(target, rows = NULL, columns = NULL) {
  check_bg_target(target)
  if (!is.null(rows)) rows <- check_listview_rows(rows, "rows")
  check_listview_column(columns, "columns", many = TRUE)
  rpa_session_check(require_interactive = FALSE)
  hwnd <- resolve_bg_hwnd(target)$hwnd
  info <- cpp_listview_info(hwnd)
  if (is.null(rows)) rows <- seq_len(info$rows)
  check_listview_range(rows, info$rows)
  heads <- info$columns
  # A list without a header (any view but "report") still has its first column.
  cols <- if (is.null(columns)) seq_len(max(1L, length(heads))) else {
    listview_column(columns, heads)
  }
  cells <- cpp_listview_read(hwnd, rows - 1L, cols - 1L)
  if (length(rows) > 0L && !any(nzchar(cells))) {
    rlang::warn(
      paste0(
        "Every cell read as empty text: this list probably draws its own cells. ",
        "Read it off the screen with rpa_listview_rect() and rpa_ocr()."),
      class = "winrpa_listview_blank"
    )
  }
  out <- as.data.frame(matrix(cells, nrow = length(rows), ncol = length(cols)),
                       stringsAsFactors = FALSE)
  nm <- if (length(heads)) heads[cols] else rep("", length(cols))
  nm[is.na(nm) | !nzchar(nm)] <- paste0("V", cols[is.na(nm) | !nzchar(nm)])
  names(out) <- make.unique(nm)
  if (!anyDuplicated(rows)) row.names(out) <- rows
  out
}

#' @rdname rpa_listview
#' @export
rpa_listview_find <- function(target, text, column = 1L, start = 1L, partial = FALSE) {
  check_bg_target(target)
  if (!is.character(text) || length(text) != 1L || is.na(text) || !nzchar(text)) {
    rlang::abort("'text' must be a single non-empty string.")
  }
  check_listview_column(column, "column")
  start <- check_listview_rows(start, "start", one = TRUE)
  if (!is.logical(partial) || length(partial) != 1L || is.na(partial)) {
    rlang::abort("'partial' must be TRUE or FALSE.")
  }
  rpa_session_check(require_interactive = FALSE)
  hwnd <- resolve_bg_hwnd(target)$hwnd
  info <- cpp_listview_info(hwnd)
  if (start > info$rows) return(NA_integer_)
  col <- listview_column(column, info$columns)
  hit <- cpp_listview_find(hwnd, enc2utf8(text), col - 1L, start - 1L, partial)
  if (hit < 0L) NA_integer_ else hit + 1L
}

#' @rdname rpa_listview
#' @export
rpa_listview_select <- function(target, row, expect = NULL) {
  check_bg_target(target)
  row <- check_listview_rows(row, "row", one = TRUE)
  if (!is.null(expect) && (!is.character(expect) || length(expect) != 1L || is.na(expect))) {
    rlang::abort("'expect' must be NULL or a single string.")
  }
  rpa_session_check(require_interactive = FALSE)
  hwnd <- resolve_bg_hwnd(target)$hwnd
  check_listview_range(row, cpp_listview_info(hwnd)$rows)
  if (!is.null(expect)) {
    found <- cpp_listview_read(hwnd, row - 1L, 0L)
    if (!identical(enc2utf8(found), enc2utf8(expect))) {
      rlang::abort(
        sprintf(paste0("Row %d now reads \"%s\", not \"%s\": the list was sorted or refreshed. ",
                       "Find the row again."), row, found, expect),
        class = "winrpa_stale_element", found = found, expected = expect
      )
    }
  }
  if (!isTRUE(cpp_listview_select(hwnd, row - 1L))) {
    rlang::abort(sprintf("The list did not select row %d (the app may have refused it).", row))
  }
  invisible(row)
}

#' @rdname rpa_listview
#' @export
rpa_listview_rect <- function(target, row, column = NULL, scroll = TRUE) {
  check_bg_target(target)
  row <- check_listview_rows(row, "row", one = TRUE)
  check_listview_column(column, "column", many = FALSE, null_ok = TRUE)
  if (!is.logical(scroll) || length(scroll) != 1L || is.na(scroll)) {
    rlang::abort("'scroll' must be TRUE or FALSE.")
  }
  rpa_session_check(require_interactive = FALSE)
  hwnd <- resolve_bg_hwnd(target)$hwnd
  info <- cpp_listview_info(hwnd)
  check_listview_range(row, info$rows)
  col <- if (is.null(column)) 0L else listview_column(column, info$columns)
  r <- cpp_listview_rect(hwnd, row - 1L, col - 1L, scroll)
  if (length(r) != 4L) {
    rlang::abort(sprintf("Row %d is not on show%s.", row,
                         if (is.null(column)) "" else " in that column"))
  }
  stats::setNames(r, c("left", "top", "right", "bottom"))
}

check_listview_rows <- function(x, arg, one = FALSE) {
  if (!is.numeric(x) || anyNA(x) || any(x < 1) || any(x != floor(x)) ||
      any(x > .Machine$integer.max) || (one && length(x) != 1L)) {
    rlang::abort(sprintf(if (one) "'%s' must be a single row number, from 1." else
      "'%s' must be row numbers, from 1.", arg))
  }
  as.integer(x)
}

check_listview_range <- function(rows, n) {
  if (length(rows) && max(rows) > n) {
    rlang::abort(sprintf("Row %d does not exist: the list has %d rows.", max(rows), n))
  }
}

check_listview_column <- function(x, arg, many = FALSE, null_ok = many) {
  if (is.null(x) && null_ok) return(invisible(TRUE))
  ok <- length(x) > 0L && !anyNA(x) && (many || length(x) == 1L) &&
    (is.character(x) || (is.numeric(x) && all(x >= 1) && all(x == floor(x))))
  if (!ok) {
    rlang::abort(sprintf("'%s' must be %s, as a number from 1 or a heading.", arg,
                         if (many) "columns" else "one column"))
  }
  invisible(TRUE)
}

# Column numbers for numbers or headings.
listview_column <- function(x, heads) {
  if (is.character(x)) {
    at <- match(x, heads)
    if (anyNA(at)) {
      rlang::abort(sprintf("No column is headed \"%s\". The headings are: %s.",
                           x[is.na(at)][1L], paste0("\"", heads, "\"", collapse = ", ")))
    }
    return(at)
  }
  if (any(x > max(1L, length(heads)))) {
    rlang::abort(sprintf("Column %d does not exist: the list has %d columns.",
                         as.integer(max(x)), length(heads)))
  }
  as.integer(x)
}
