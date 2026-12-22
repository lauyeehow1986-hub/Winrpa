# Image-template fallback: find and click a picture of a control when UI
# Automation cannot see it (Citrix/RDP sessions, canvas UIs, remote viewers).

image_check_template <- function(template) {
  if (!is.character(template) || length(template) != 1L || is.na(template) || !nzchar(template)) {
    rlang::abort("'template' must be a single image file path.")
  }
  if (!file.exists(template) || dir.exists(template)) {
    rlang::abort(sprintf("Template image '%s' does not exist.", template))
  }
  normalizePath(template, winslash = "/", mustWork = TRUE)
}

image_check_threshold <- function(threshold) {
  if (!is.numeric(threshold) || length(threshold) != 1L || is.na(threshold) ||
      threshold <= 0 || threshold > 1) {
    rlang::abort("'threshold' must be a single number in (0, 1].")
  }
  as.numeric(threshold)
}

# Search region as integer c(x, y, width, height); zeros mean "everything".
image_region <- function(region) {
  if (is.null(region)) {
    return(c(0L, 0L, 0L, 0L))
  }
  if (inherits(region, "winrpa_element")) {
    info <- cpp_uia_element_info(region$ptr)
    w <- as.integer(info$right) - as.integer(info$left)
    h <- as.integer(info$bottom) - as.integer(info$top)
    if (is.na(w) || is.na(h) || w <= 0L || h <= 0L) {
      rlang::abort("The 'region' element has no on-screen rectangle.")
    }
    return(c(as.integer(info$left), as.integer(info$top), w, h))
  }
  if (!is.numeric(region) || length(region) != 4L || anyNA(region) || any(region[3:4] <= 0)) {
    rlang::abort("'region' must be NULL, a winrpa_element, or c(x, y, width, height) with positive size.")
  }
  as.integer(round(region))
}

image_matches_df <- function(res) {
  w <- as.integer(res$width)
  h <- as.integer(res$height)
  data.frame(
    x = as.integer(res$x),
    y = as.integer(res$y),
    width = w,
    height = h,
    center_x = as.integer(res$x) + w %/% 2L,
    center_y = as.integer(res$y) + h %/% 2L,
    score = as.numeric(res$score),
    stringsAsFactors = FALSE
  )
}

#' Find, wait for, and click an image on the screen
#'
#' An image-template fallback for applications whose controls UI Automation
#' cannot see: Citrix and RDP sessions, canvas-drawn interfaces, remote
#' viewers. Give a small picture of the control (a button, an icon, a label)
#' and winrpa locates it on the screen by grayscale normalised
#' cross-correlation, coarse-to-fine, in native code (no OpenCV).
#'
#' Make a template with `rpa_screenshot(path, region = c(x, y, w, h))`, the
#' Snipping Tool (PNG), or let [rpa_record_start()] save one per click with
#' `image_dir =`. Templates work best when they:
#' * come from the same display scaling (DPI) and theme they will be matched
#'   against, since matching is not scale-invariant;
#' * include some unique detail (text, an icon edge), not just a flat colour;
#' * are small (20--150 px a side): larger templates are slower and more
#'   sensitive to nearby changes.
#'
#' @section A window that Windows scales:
#' On a display scaled above 100%, Windows draws a DPI-unaware application
#' (and a system-aware one on a monitor whose scale differs from the
#' system's) at 96 DPI and stretches the bitmap on screen, so a template cut
#' at 100% no longer matches it there. When `region` is a window element (it
#' has a native window handle) and Windows scales that window, the template is
#' matched against the window's own unscaled rendering (`PrintWindow`)
#' instead of the screen, and each match is mapped back to screen pixels; the
#' returned data.frame's `source` attribute is then `"window"` (else
#' `"screen"`). `options(winrpa.window_capture = FALSE)` always searches the
#' screen. [rpa_ocr()] does the same.
#'
#' @param template Path to the template image: BMP, PNG, JPEG, GIF or TIFF
#'   (only BMP outside Windows).
#' @param region Where to look: `NULL` (all monitors), a `winrpa_element` such
#'   as a window from [rpa_wait_window()] (its current rectangle), or screen
#'   pixels `c(x, y, width, height)`. A smaller region is faster and avoids
#'   look-alikes elsewhere.
#' @param threshold Minimum match score in (0, 1]; 1 is a pixel-perfect match.
#'   Lower it (e.g. 0.8) for anti-aliased text or slightly changed states.
#' @param all If `TRUE`, return every non-overlapping match above `threshold`
#'   (best first, at most 50) instead of only the best.
#' @param haystack Optional image file to search instead of the live screen
#'   (coordinates are then pixels of that image). Useful for testing templates
#'   against a saved screenshot.
#' @param timeout Seconds to keep looking before failing.
#' @param interval Seconds between screen captures while waiting.
#' @param button Mouse button.
#' @param clicks Number of clicks (2 for a double-click).
#' @param offset Pixels `c(dx, dy)` from the match centre to click, for a
#'   template that shows a label next to the control you want.
#' @return `rpa_find_image()` returns a data.frame with one row per match
#'   (`x`, `y`, `width`, `height`, `center_x`, `center_y`, `score`), with zero
#'   rows when nothing scores above `threshold`, and a `source` attribute
#'   (`"screen"`, `"window"`, or none for a `haystack` file). `rpa_wait_image()` returns
#'   the best match row and errors on timeout. `rpa_click_image()` invisibly
#'   returns the match it clicked.
#' @seealso [rpa_screenshot()] to cut a template, [rpa_record_start()] for
#'   recording with image fallback.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' # Cut a template from the screen once ...
#' rpa_screenshot("ok_button.bmp", region = c(820, 600, 90, 32))
#' # ... then find and click it later, wherever it has moved to.
#' rpa_find_image("ok_button.bmp")
#' rpa_click_image("ok_button.bmp", timeout = 15)
#'
#' # Test a template against a saved screenshot, no live screen needed.
#' rpa_find_image("ok_button.bmp", haystack = "screen.png", all = TRUE)
rpa_find_image <- function(template,
                           region = NULL,
                           threshold = 0.9,
                           all = FALSE,
                           haystack = NULL) {
  template <- image_check_template(template)
  threshold <- image_check_threshold(threshold)
  if (!is.logical(all) || length(all) != 1L || is.na(all)) {
    rlang::abort("'all' must be TRUE or FALSE.")
  }
  hay <- ""
  if (!is.null(haystack)) {
    hay <- image_check_template(haystack)
    if (inherits(region, "winrpa_element")) {
      rlang::abort("With 'haystack', 'region' must be c(x, y, width, height) in image pixels.")
    }
  } else {
    rpa_session_check()
    try(rpa_try_enable_dpi_awareness(), silent = TRUE)
  }
  if (nzchar(hay)) {
    return(image_matches_df(cpp_image_find(template, hay, image_region(region), threshold,
                                           if (isTRUE(all)) 50L else 1L)))
  }
  image_find_live(template, region, threshold, if (isTRUE(all)) 50L else 1L)
}

# Matches on the live screen, or in the window's own rendering when Windows scales the window
# `region` belongs to (see scaled_window() in ocr.R); coordinates are screen pixels either way.
image_find_live <- function(template, region, threshold, n) {
  win <- scaled_window(region)
  if (is.null(win)) {
    out <- image_matches_df(cpp_image_find(template, "", image_region(region), threshold, n))
    attr(out, "source") <- "screen"
    return(out)
  }
  tmp <- tempfile("winrpa_image_", fileext = ".bmp")
  on.exit(unlink(tmp), add = TRUE)
  cpp_capture_window_bmp(win$root, tmp)
  res <- cpp_image_find(template, normalizePath(tmp, winslash = "/", mustWork = TRUE),
                        window_capture_region(image_region(region), win), threshold, n)
  res <- window_boxes_to_screen(res, win)
  res$x <- round(res$x)
  res$y <- round(res$y)
  res$width <- round(res$width)
  res$height <- round(res$height)
  out <- image_matches_df(res)
  attr(out, "source") <- "window"
  out
}

#' @rdname rpa_find_image
#' @export
rpa_wait_image <- function(template,
                           timeout = 10,
                           region = NULL,
                           threshold = 0.9,
                           interval = 0.25) {
  template <- image_check_template(template)
  threshold <- image_check_threshold(threshold)
  if (!is.numeric(interval) || length(interval) != 1L || is.na(interval) || interval <= 0) {
    rlang::abort("'interval' must be a positive number.")
  }
  rpa_session_check()
  try(rpa_try_enable_dpi_awareness(), silent = TRUE)
  # Resolve an element region on every poll: the window may move.
  probe <- function() {
    m <- image_find_live(template, region, threshold, 1L)
    if (nrow(m) > 0L) m[1L, , drop = FALSE] else NULL
  }
  deadline <- proc.time()[["elapsed"]] + timeout
  rpa_wait_for(
    function() {
      m <- probe()
      if (is.null(m) && proc.time()[["elapsed"]] < deadline) Sys.sleep(max(0, interval - 0.05))
      m
    },
    timeout = timeout,
    label = sprintf("image '%s' (threshold %.2f)", basename(template), threshold)
  )
}

#' @rdname rpa_find_image
#' @export
rpa_click_image <- function(template,
                            button = c("left", "right", "middle"),
                            clicks = 1L,
                            offset = c(0, 0),
                            timeout = 10,
                            region = NULL,
                            threshold = 0.9) {
  button <- match.arg(button)
  if (!is.numeric(offset) || length(offset) != 2L || anyNA(offset)) {
    rlang::abort("'offset' must be numeric c(dx, dy).")
  }
  m <- rpa_wait_image(template, timeout = timeout, region = region, threshold = threshold)
  rpa_mouse_click(
    x = m$center_x + as.integer(round(offset[[1L]])),
    y = m$center_y + as.integer(round(offset[[2L]])),
    button = button,
    clicks = clicks
  )
  invisible(m)
}
