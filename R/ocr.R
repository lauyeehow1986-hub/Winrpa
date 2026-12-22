# OCR fallback: read and find text on the screen with the OCR engine built into
# Windows 10/11 (Windows.Media.Ocr), for UIs that UI Automation cannot see into.

ocr_check_scale <- function(scale) {
  if (!is.numeric(scale) || length(scale) != 1L || is.na(scale) || scale < 1 || scale > 4) {
    rlang::abort("'scale' must be a single number between 1 and 4.")
  }
  as.numeric(scale)
}

ocr_check_language <- function(language) {
  if (is.null(language)) {
    return("")
  }
  if (!is.character(language) || length(language) != 1L || is.na(language) || !nzchar(language)) {
    rlang::abort("'language' must be NULL or a single BCP-47 tag such as \"en-US\".")
  }
  language
}

ocr_words_df <- function(res) {
  w <- as.numeric(res$width)
  h <- as.numeric(res$height)
  x <- as.numeric(res$x)
  y <- as.numeric(res$y)
  df <- data.frame(
    text = as.character(res$text),
    line = as.integer(res$line),
    x = as.integer(round(x)),
    y = as.integer(round(y)),
    width = as.integer(round(w)),
    height = as.integer(round(h)),
    center_x = as.integer(round(x + w / 2)),
    center_y = as.integer(round(y + h / 2)),
    stringsAsFactors = FALSE
  )
  attr(df, "lines") <- as.character(res$lines)
  attr(df, "language") <- res$language
  attr(df, "region") <- as.integer(res$region)
  df
}

#' Read and find text on the screen by OCR
#'
#' A text fallback for applications whose controls UI Automation cannot see:
#' Citrix and RDP sessions, VNC viewers, canvas- or GPU-drawn interfaces (Dear
#' ImGui, Kivy, game-engine tools), Java Swing without the Access Bridge,
#' owner-drawn grid cells. winrpa uses the OCR engine that ships with
#' Windows 10 and 11 (`Windows.Media.Ocr`): no Tesseract, no Python, no
#' network, no extra install beyond a Windows OCR language pack, which every
#' Windows display language already has.
#'
#' `rpa_ocr()` returns every recognised word with its rectangle.
#' `rpa_ocr_text()` returns the recognised lines as one string.
#' `rpa_find_text()` searches the words for a word or phrase (phrases match
#' across consecutive words of one line) and returns the matching boxes;
#' `rpa_wait_text()` waits for one; `rpa_click_text()` clicks it.
#'
#' Small UI fonts read much better upscaled, so the capture is enlarged by
#' `scale` (default 2) before recognition; coordinates are always returned in
#' screen pixels (or image pixels with `image =`). A region under 48 pixels
#' high or wide (one grid row, a status bar) is also given a margin in its own
#' background colour, because the engine returns nothing for very thin images
#' and misreads text that touches the edge. OCR is slower than UI
#' Automation (typically 50--300 ms for a window) and can misread look-alike
#' characters (`0`/`O`, `1`/`l`), so prefer UI Automation selectors when
#' they work, keep the region small, and verify what you typed by reading it
#' back.
#'
#' @section A window that Windows scales:
#' On a display scaled above 100%, Windows draws a DPI-unaware application
#' (and a system-aware one on a monitor whose scale differs from the
#' system's) at 96 DPI and stretches the bitmap on screen, which blurs its
#' text. When `region` is a window element (it has a native window handle) and
#' Windows scales that window, `rpa_ocr()` reads the window's own unscaled
#' rendering (`PrintWindow`) instead of the screen, and maps each word's
#' rectangle back to screen pixels. The words then come from the window even
#' where another window covers it. The returned data.frame's `source`
#' attribute is `"window"` in that case, and `"screen"` (or `"image"`)
#' otherwise. `options(winrpa.window_capture = FALSE)` always reads the
#' screen. [rpa_find_image()] does the same.
#'
#' @param region Where to read: `NULL` (all monitors), a `winrpa_element`
#'   such as a window (its current rectangle), or pixels
#'   `c(x, y, width, height)`.
#' @param image Optional image file (BMP, PNG, JPEG, GIF, TIFF) to read
#'   instead of the live screen; `region` is then in image pixels.
#' @param scale Upscale factor in \[1, 4\] applied before recognition
#'   (cubic interpolation). The find, wait and click functions accept several
#'   and try each in turn until the text is found.
#' @param language `NULL` for the user's profile languages, or a BCP-47 tag
#'   such as `"en-US"` whose Windows OCR language pack is installed.
#' @param text Text to find. A plain string matches case-insensitively
#'   against whole words or a phrase of consecutive words; with
#'   `regex = TRUE` it is a regular expression matched against each line.
#' @param regex Treat `text` as a regular expression.
#' @param ignore_case Ignore case when matching.
#' @param all Return every match instead of only the first (top-to-bottom,
#'   left-to-right).
#' @param timeout Seconds to keep looking before failing.
#' @param interval Seconds between attempts while waiting.
#' @param button,clicks,offset Passed to the click, as in [rpa_click_image()].
#' @param words For `rpa_find_text()`: a data.frame from `rpa_ocr()` to search
#'   instead of capturing again (several lookups from one read). `region`,
#'   `image`, `scale` and `language` are then ignored.
#' @return `rpa_ocr()` returns a data.frame of words (`text`, `line`, `x`,
#'   `y`, `width`, `height`, `center_x`, `center_y`) with attributes `lines`
#'   (the recognised line texts), `language`, `region` and `source`.
#'   `rpa_find_text()` returns a data.frame of matches (`text`, `line`,
#'   rectangle and centre columns) with zero rows when nothing matches.
#'   `rpa_wait_text()` returns the first match and errors on timeout.
#'   `rpa_click_text()` invisibly returns the match it clicked.
#' @seealso [rpa_find_image()] for icons, [rpa_wait_screen_change()] to see
#'   that an action did something.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' w <- rpa_wait_window("CardioSys")
#' words <- rpa_ocr(w)
#' attr(words, "lines")
#' rpa_find_text("Export PDF", region = w)
#' rpa_click_text("Log in", region = w, timeout = 10)
rpa_ocr <- function(region = NULL, image = NULL, scale = 2, language = NULL) {
  scale <- ocr_check_scale(scale)
  language <- ocr_check_language(language)
  path <- ""
  if (!is.null(image)) {
    path <- image_check_template(image)
    if (inherits(region, "winrpa_element")) {
      rlang::abort("With 'image', 'region' must be c(x, y, width, height) in image pixels.")
    }
  } else {
    rpa_session_check()
    try(rpa_try_enable_dpi_awareness(), silent = TRUE)
    win <- scaled_window(region)
    if (!is.null(win)) {
      return(ocr_from_window(win, image_region(region), scale, language))
    }
  }
  out <- ocr_words_df(cpp_ocr(path, image_region(region), scale, language,
                              as.integer(getOption("winrpa.ocr_interp", 4L))))
  attr(out, "source") <- if (nzchar(path)) "image" else "screen"
  out
}

# The window `region` belongs to, when Windows stretches that window's bitmap on screen (its DPI
# differs from its monitor's); else NULL. Needs a per-monitor-aware robot: only then are UIA
# rectangles, the window rectangle and the capture all in physical pixels.
scaled_window <- function(region) {
  if (!inherits(region, "winrpa_element") || isFALSE(getOption("winrpa.window_capture", TRUE))) {
    return(NULL)
  }
  info <- tryCatch(cpp_uia_element_info(region$ptr), error = function(e) NULL)
  if (is.null(info) || !nzchar(info$hwnd)) return(NULL)
  aw <- tryCatch(cpp_get_display_metrics()$dpi_awareness, error = function(e) "")
  if (!identical(aw, "per_monitor")) return(NULL)
  ws <- tryCatch(cpp_window_scaling(info$hwnd), error = function(e) NULL)
  if (is.null(ws) || isTRUE(ws$iconic) || ws$window_dpi <= 0L || ws$window_dpi == ws$monitor_dpi) {
    return(NULL)
  }
  ws$factor <- ws$monitor_dpi / ws$window_dpi
  ws
}

# Screen rectangle c(x, y, width, height) -> the matching rectangle in a window capture whose
# content is drawn at 1/factor size from the capture's top-left corner.
window_capture_region <- function(rect, win) {
  f <- win$factor
  cw <- floor((win$right - win$left) / f)
  ch <- floor((win$bottom - win$top) / f)
  x0 <- max(0, floor((rect[[1L]] - win$left) / f))
  y0 <- max(0, floor((rect[[2L]] - win$top) / f))
  x1 <- min(cw, ceiling((rect[[1L]] + rect[[3L]] - win$left) / f))
  y1 <- min(ch, ceiling((rect[[2L]] + rect[[4L]] - win$top) / f))
  if (x1 <= x0 || y1 <= y0) {
    rlang::abort("The 'region' element lies outside its window.")
  }
  as.integer(c(x0, y0, x1 - x0, y1 - y0))
}

# Word boxes from a window capture -> screen pixels.
window_boxes_to_screen <- function(res, win) {
  f <- win$factor
  res$x <- win$left + as.numeric(res$x) * f
  res$y <- win$top + as.numeric(res$y) * f
  res$width <- as.numeric(res$width) * f
  res$height <- as.numeric(res$height) * f
  res
}

ocr_from_window <- function(win, rect, scale, language) {
  tmp <- tempfile("winrpa_ocr_", fileext = ".bmp")
  on.exit(unlink(tmp), add = TRUE)
  cpp_capture_window_bmp(win$root, tmp)
  res <- cpp_ocr(normalizePath(tmp, winslash = "/", mustWork = TRUE), window_capture_region(rect, win),
                 scale, language, as.integer(getOption("winrpa.ocr_interp", 4L)))
  res <- window_boxes_to_screen(res, win)
  res$region <- as.integer(rect)
  out <- ocr_words_df(res)
  attr(out, "source") <- "window"
  out
}

#' @rdname rpa_ocr
#' @export
rpa_ocr_text <- function(region = NULL, image = NULL, scale = 2, language = NULL) {
  words <- rpa_ocr(region = region, image = image, scale = scale, language = language)
  paste(attr(words, "lines"), collapse = "\n")
}

ocr_norm <- function(x, ignore_case) {
  x <- gsub("\\s+", " ", trimws(x))
  if (ignore_case) tolower(x) else x
}

# Match `text` in the words of `words`; returns a data.frame of match boxes.
ocr_match <- function(words, text, regex = FALSE, ignore_case = TRUE) {
  empty <- data.frame(
    text = character(), line = integer(), x = integer(), y = integer(),
    width = integer(), height = integer(), center_x = integer(), center_y = integer(),
    stringsAsFactors = FALSE
  )
  if (nrow(words) == 0L) {
    return(empty)
  }
  out <- list()
  for (ln in unique(words$line)) {
    wl <- words[words$line == ln, , drop = FALSE]
    wl <- wl[order(wl$x), , drop = FALSE]
    # Rebuild the line with one space between words, remembering where each
    # word starts and ends so a character match maps back to word boxes.
    toks <- wl$text
    starts <- cumsum(c(1L, nchar(toks)[-length(toks)] + 1L))
    ends <- starts + nchar(toks) - 1L
    line_txt <- paste(toks, collapse = " ")
    if (regex) {
      m <- gregexpr(text, line_txt, ignore.case = ignore_case, perl = TRUE)[[1L]]
      hits <- if (m[1L] == -1L) integer() else as.integer(m)
      lens <- if (m[1L] == -1L) integer() else attr(m, "match.length")
    } else {
      needle <- ocr_norm(text, ignore_case)
      # Menu text ends in "..." and labels in ":"; OCR often misreads those,
      # so match on the text without leading or trailing punctuation.
      core <- gsub("^[[:punct:]]+|[[:punct:]]+$", "", needle)
      if (nzchar(core)) needle <- core
      hay <- if (ignore_case) tolower(line_txt) else line_txt
      hits <- integer()
      lens <- integer()
      from <- 1L
      repeat {
        pos <- regexpr(needle, substring(hay, from), fixed = TRUE)
        if (pos == -1L) break
        s <- from + as.integer(pos) - 1L
        e <- s + nchar(needle) - 1L
        # Whole words: start at a word start; end at a word end or before
        # punctuation OCR glued on ("PDF..." often reads as "PDF--").
        after <- substr(hay, e + 1L, e + 1L)
        if (s %in% starts && (after == "" || !grepl("[[:alnum:]]", after))) {
          hits <- c(hits, s)
          lens <- c(lens, nchar(needle))
        }
        from <- s + 1L
      }
      jneedle <- gsub(" ", "", needle, fixed = TRUE)
      if (length(hits) == 0L && nzchar(jneedle) && nrow(wl) > 1L) {
        # Windows OCR splits a word where two glyphs nearly touch ("Haemodynami cs",
        # "angi ogram"). Retry with the spaces dropped, still matching whole words only.
        ltoks <- if (ignore_case) tolower(toks) else toks
        joined <- paste(ltoks, collapse = "")
        jstart <- cumsum(c(1L, nchar(ltoks)[-length(ltoks)]))
        jend <- jstart + nchar(ltoks) - 1L
        from <- 1L
        repeat {
          pos <- regexpr(jneedle, substring(joined, from), fixed = TRUE)
          if (pos == -1L) break
          js <- from + as.integer(pos) - 1L
          je <- js + nchar(jneedle) - 1L
          a <- match(js, jstart)
          b <- which(jend >= je)[1L]
          tail_ok <- !is.na(b) && (jend[b] == je || !grepl("[[:alnum:]]", substr(joined, je + 1L, je + 1L)))
          if (!is.na(a) && tail_ok && b > a) {
            hits <- c(hits, starts[a])
            lens <- c(lens, ends[b] - starts[a] + 1L)
          }
          from <- js + 1L
        }
      }
    }
    for (k in seq_along(hits)) {
      s <- hits[[k]]
      e <- s + lens[[k]] - 1L
      if (lens[[k]] <= 0L) next
      idx <- which(ends >= s & starts <= e)
      if (length(idx) == 0L) next
      x0 <- min(wl$x[idx])
      y0 <- min(wl$y[idx])
      x1 <- max(wl$x[idx] + wl$width[idx])
      y1 <- max(wl$y[idx] + wl$height[idx])
      out[[length(out) + 1L]] <- data.frame(
        text = paste(wl$text[idx], collapse = " "),
        line = as.integer(ln),
        x = x0, y = y0, width = x1 - x0, height = y1 - y0,
        center_x = as.integer(round((x0 + x1) / 2)),
        center_y = as.integer(round((y0 + y1) / 2)),
        stringsAsFactors = FALSE
      )
    }
  }
  if (length(out) == 0L) {
    return(empty)
  }
  res <- do.call(rbind, out)
  res <- res[order(res$y, res$x), , drop = FALSE]
  rownames(res) <- NULL
  res
}

ocr_check_text <- function(text) {
  if (!is.character(text) || length(text) != 1L || is.na(text) || !nzchar(trimws(text))) {
    rlang::abort("'text' must be a single non-empty string.")
  }
  text
}

#' @rdname rpa_ocr
#' @export
rpa_find_text <- function(text,
                          region = NULL,
                          regex = FALSE,
                          ignore_case = TRUE,
                          all = FALSE,
                          image = NULL,
                          scale = c(2, 3),
                          language = NULL,
                          words = NULL) {
  text <- ocr_check_text(text)
  if (!is.null(words)) {
    # Search a capture already read with rpa_ocr(): several lookups, one OCR.
    if (!is.data.frame(words) || !all(c("text", "line", "x", "y", "width", "height") %in% names(words))) {
      rlang::abort("'words' must be a data.frame returned by rpa_ocr().")
    }
    m <- ocr_match(words, text, regex = isTRUE(regex), ignore_case = isTRUE(ignore_case))
    if (!isTRUE(all) && nrow(m) > 1L) m <- m[1L, , drop = FALSE]
    return(m)
  }
  if (!is.numeric(scale) || length(scale) < 1L || anyNA(scale)) {
    rlang::abort("'scale' must be one or more numbers between 1 and 4.")
  }
  # Small text reads best at different scales; try each until one matches.
  for (sc in scale) {
    words <- rpa_ocr(region = region, image = image, scale = sc, language = language)
    m <- ocr_match(words, text, regex = isTRUE(regex), ignore_case = isTRUE(ignore_case))
    if (nrow(m) > 0L) break
  }
  if (!isTRUE(all) && nrow(m) > 1L) m <- m[1L, , drop = FALSE]
  m
}

#' @rdname rpa_ocr
#' @export
rpa_wait_text <- function(text,
                          timeout = 10,
                          region = NULL,
                          regex = FALSE,
                          ignore_case = TRUE,
                          scale = c(2, 3),
                          language = NULL,
                          interval = 0.25) {
  text <- ocr_check_text(text)
  if (!is.numeric(interval) || length(interval) != 1L || is.na(interval) || interval <= 0) {
    rlang::abort("'interval' must be a positive number.")
  }
  deadline <- proc.time()[["elapsed"]] + timeout
  rpa_wait_for(
    function() {
      m <- rpa_find_text(text, region = region, regex = regex, ignore_case = ignore_case,
                         scale = scale, language = language)
      if (nrow(m) == 0L) {
        if (proc.time()[["elapsed"]] < deadline) Sys.sleep(interval)
        return(NULL)
      }
      m[1L, , drop = FALSE]
    },
    timeout = timeout,
    label = sprintf("text '%s' on screen (OCR)", text)
  )
}

#' @rdname rpa_ocr
#' @export
rpa_click_text <- function(text,
                           button = c("left", "right", "middle"),
                           clicks = 1L,
                           offset = c(0, 0),
                           timeout = 10,
                           region = NULL,
                           regex = FALSE,
                           ignore_case = TRUE,
                           scale = c(2, 3),
                           language = NULL) {
  button <- match.arg(button)
  if (!is.numeric(offset) || length(offset) != 2L || anyNA(offset)) {
    rlang::abort("'offset' must be numeric c(dx, dy).")
  }
  m <- rpa_wait_text(text, timeout = timeout, region = region, regex = regex,
                     ignore_case = ignore_case, scale = scale, language = language)
  rpa_mouse_click(
    x = m$center_x + as.integer(round(offset[[1L]])),
    y = m$center_y + as.integer(round(offset[[2L]])),
    button = button,
    clicks = clicks
  )
  invisible(m)
}

#' Detect whether part of the screen changed
#'
#' A cheap "did my action do anything?" check for applications that UI
#' Automation cannot see. `rpa_screen_signature()` captures a region and
#' reduces it to block-averaged gray levels; `rpa_screen_changed()` compares
#' two signatures; `rpa_wait_screen_change()` takes a signature, runs nothing,
#' and waits until the region differs from it (call it right after the
#' action, passing the signature you took before).
#'
#' A block counts as changed when its mean gray level moves by more than
#' `tolerance`; the region has changed when more than `min_fraction` of its
#' blocks did. The defaults ignore a blinking caret and anti-aliasing noise
#' but catch a dialog, a new tab page or a list that scrolled.
#'
#' @param region `NULL` (all monitors), a `winrpa_element`, or
#'   `c(x, y, width, height)`.
#' @param block Block size in pixels.
#' @param before,after Signatures from `rpa_screen_signature()`.
#' @param tolerance Gray-level change (0--255) for a block to count.
#' @param min_fraction Fraction of blocks that must change.
#' @param timeout,interval Seconds to wait, and between captures.
#' @return `rpa_screen_signature()` returns a `winrpa_screen_signature`
#'   object. `rpa_screen_changed()` returns `TRUE` or `FALSE` with the
#'   changed fraction as attribute `fraction`. `rpa_wait_screen_change()`
#'   returns the new signature, or errors on timeout.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' w <- rpa_wait_window("CardioSys")
#' before <- rpa_screen_signature(w)
#' rpa_key_chord("f5")
#' rpa_wait_screen_change(before, timeout = 5)
rpa_screen_signature <- function(region = NULL, block = 8L) {
  if (!is.numeric(block) || length(block) != 1L || is.na(block) || block < 1) {
    rlang::abort("'block' must be a positive integer.")
  }
  rpa_session_check()
  try(rpa_try_enable_dpi_awareness(), silent = TRUE)
  res <- cpp_region_signature(image_region(region), as.integer(block))
  structure(
    list(px = res$px, width = res$width, height = res$height,
         region = as.integer(res$region), block = as.integer(block), source = region),
    class = "winrpa_screen_signature"
  )
}

#' @rdname rpa_screen_signature
#' @export
rpa_screen_changed <- function(before, after, tolerance = 12, min_fraction = 0.002) {
  if (!inherits(before, "winrpa_screen_signature") || !inherits(after, "winrpa_screen_signature")) {
    rlang::abort("'before' and 'after' must come from rpa_screen_signature().")
  }
  if (!identical(before$region, after$region) || before$block != after$block) {
    return(structure(TRUE, fraction = 1))
  }
  frac <- mean(abs(before$px - after$px) > tolerance)
  structure(frac > min_fraction, fraction = frac)
}

#' @rdname rpa_screen_signature
#' @export
rpa_wait_screen_change <- function(before,
                                   timeout = 5,
                                   tolerance = 12,
                                   min_fraction = 0.002,
                                   interval = 0.1) {
  if (!inherits(before, "winrpa_screen_signature")) {
    rlang::abort("'before' must come from rpa_screen_signature().")
  }
  deadline <- proc.time()[["elapsed"]] + timeout
  rpa_wait_for(
    function() {
      region <- if (inherits(before$source, "winrpa_element")) before$source else before$region
      now <- rpa_screen_signature(region, before$block)
      if (isTRUE(rpa_screen_changed(before, now, tolerance, min_fraction))) {
        return(now)
      }
      if (proc.time()[["elapsed"]] < deadline) Sys.sleep(interval)
      NULL
    },
    timeout = timeout,
    label = "the screen region to change"
  )
}
