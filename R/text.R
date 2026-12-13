#' Read and Locate Text Through UIA TextPattern
#'
#' Terminals (the console host, Windows Terminal), document views and rich edit
#' controls expose their text through the UIA `TextPattern`, not as one element
#' per widget. `rpa_text_read()` reads it. A terminal returns one visible range
#' per screen row, so each row of the result is one row of the screen, with its
#' bounding rectangle in screen pixels.
#'
#' `rpa_text_find()` finds a string in the visible rows and returns where it is,
#' as a screen row and column and as the pixel centre of the match, so a
#' character cell can be clicked. Columns are counted in characters, and a cell
#' is the row's width divided by its character count: this holds for a
#' fixed-width terminal grid, not for proportional text.
#'
#' @param target A `winrpa_element` that supports `TextPattern`: for a console
#'   window, its text area; for Windows Terminal, the `TermControl` element.
#' @param visible `TRUE` (default) reads the visible ranges, one per screen row
#'   in a terminal. `FALSE` reads the whole document, scrollback included, as
#'   one string.
#'
#' @return `rpa_text_read()` returns a data frame with one row per range:
#'   `row` (1-based), `text`, and the first bounding rectangle `left`, `top`,
#'   `width`, `height` (`NA` when the range has none, such as an empty row).
#'   The rows joined by newlines are in `attr(, "text")`.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' con <- rpa_find(rpa_window("Command Prompt"), control_type = "Document")
#' rpa_text_read(con)$text
rpa_text_read <- function(target, visible = TRUE) {
  assert_element(target)
  if (!is.logical(visible) || length(visible) != 1L || is.na(visible)) {
    rlang::abort("'visible' must be TRUE or FALSE.")
  }
  rpa_session_check()
  text_split_ranges(cpp_uia_text_read(target$ptr, isTRUE(visible)))
}

#' @rdname rpa_text_read
#' @param pattern Text to look for.
#' @param fixed `TRUE` (default) matches `pattern` literally; `FALSE` treats it
#'   as a regular expression.
#' @param lines Optional result of an earlier `rpa_text_read()`, to search
#'   without reading again.
#' @return `rpa_text_find()` returns a data frame with one row per match:
#'   `row`, `col` (1-based character column), `match`, the row's `text`, and
#'   `x`, `y`, the pixel centre of the match. It has no rows when nothing
#'   matches.
#' @export
rpa_text_find <- function(target, pattern, fixed = TRUE, lines = NULL) {
  if (!is.character(pattern) || length(pattern) != 1L || is.na(pattern) || !nzchar(pattern)) {
    rlang::abort("'pattern' must be a single non-empty string.")
  }
  if (is.null(lines)) lines <- rpa_text_read(target)
  hits <- lapply(seq_len(nrow(lines)), function(i) {
    m <- gregexpr(pattern, lines$text[i], fixed = isTRUE(fixed))[[1]]
    if (m[1] < 0L) return(NULL)
    len <- attr(m, "match.length")
    data.frame(row = lines$row[i], col = as.integer(m), match = substring(lines$text[i], m, m + len - 1L),
               text = lines$text[i], len = len, stringsAsFactors = FALSE)
  })
  hits <- do.call(rbind, hits)
  if (is.null(hits)) {
    return(data.frame(row = integer(), col = integer(), match = character(), text = character(),
                      x = numeric(), y = numeric(), stringsAsFactors = FALSE))
  }
  xy <- text_cell_xy(lines, hits$row, hits$col + (hits$len - 1) / 2)
  hits$x <- xy$x
  hits$y <- xy$y
  hits$len <- NULL
  hits
}

# The text ranges and rectangles a TextPattern returned, as one row per screen line.
text_split_ranges <- function(res) {
  # A provider may return one range per row (Windows Terminal) or the whole screen as one range
  # with CRLF between rows (the console host). Split ranges into rows; a range's rectangles are
  # one per row, so pair them when the counts agree, else lay the rows out on the first one's grid.
  rows <- list()
  for (k in seq_along(res$text)) {
    t <- sub("(\r?\n)$", "", res$text[[k]])
    lines <- strsplit(t, "\r?\n")[[1]]
    if (!length(lines)) lines <- ""
    rc <- res$rects[[k]]
    m <- matrix(if (length(rc) >= 4L) rc[seq_len(4L * (length(rc) %/% 4L))] else NA_real_, ncol = 4L, byrow = TRUE)
    if (nrow(m) != length(lines)) {
      m <- cbind(m[1, 1], m[1, 2] + (seq_along(lines) - 1) * m[1, 4], m[1, 3], m[1, 4])
    }
    rows[[k]] <- data.frame(text = lines, left = m[, 1], top = m[, 2], width = m[, 3], height = m[, 4],
                            stringsAsFactors = FALSE)
  }
  out <- do.call(rbind, rows)
  if (is.null(out)) out <- data.frame(text = character(), left = numeric(), top = numeric(),
                                      width = numeric(), height = numeric(), stringsAsFactors = FALSE)
  out <- cbind(row = seq_len(nrow(out)), out)
  text <- out$text
  attr(out, "text") <- paste(text, collapse = "\n")
  out
}

# Pixel centre of character column `col` (1-based, may be fractional) on screen row `row`. A
# row's rectangle spans its characters, so a cell is the width over the character count.
text_cell_xy <- function(lines, row, col) {
  i <- match(row, lines$row)
  n <- pmax(nchar(lines$text[i]), 1L)
  cw <- lines$width[i] / n
  list(x = round(lines$left[i] + (col - 0.5) * cw), y = round(lines$top[i] + lines$height[i] / 2))
}
