#' Click a UI Automation Element
#'
#' Activates a control via `InvokePattern` when available in `"auto"` or
#' `"invoke"` mode, or scrolls off-screen controls into view and re-queries the
#' updated bounding-rectangle center before dispatching mouse click injection.
#'
#' In `"auto"` mode, list, data-grid and tree items are clicked with the mouse
#' rather than invoked: for those items `InvokePattern` means "activate"
#' (the same as a double-click), which opens the item instead of selecting it.
#'
#' @section Actions that open a dialog:
#' Pattern actions (`rpa_click()` by invoke, [rpa_select()], [rpa_toggle()],
#' [rpa_expand()], [rpa_collapse()]) wait at most
#' `getOption("winrpa.action_timeout", 2)` seconds for the application to
#' finish. Many applications answer a click by opening a modal dialog (a
#' warning, a Save As dialog) and only return from the click once that dialog
#' closes. When the time limit passes, the action is treated as delivered and
#' winrpa carries on, so the script can find and answer the dialog with
#' [rpa_wait_window()].
#'
#' @param target A `winrpa_element` object.
#' @param button Mouse button to use when clicking (`"left"`, `"right"`, or
#'   `"middle"`).
#' @param clicks Integer click count (`>= 1`).
#' @param method Click dispatch strategy: `"auto"`, `"invoke"`, or `"mouse"`.
#'   Before a mouse click, winrpa checks that the window under the click point belongs to
#'   the target's process. If another app's window covers it (a firewall or UAC-style
#'   prompt, a toast, a chat window), the target's window is brought forward once; if it is
#'   still covered, the click stops with an error of class `winrpa_click_covered` instead of
#'   clicking the wrong window. `options(winrpa.click_hit_test = FALSE)` turns the check off.
#'   A mouse click goes to the centre of the part of the element that is on the screen. If
#'   none of it is (its window extends past the screen edge), the click stops with an error of
#'   class `winrpa_click_offscreen`: mouse input is clamped to the screen, so the click would land
#'   on the nearest screen edge instead. If the element under that point is not the target, part
#'   of it or one of its containers (a list row wider than the list's visible area has its centre
#'   under the list's scroll bar or a pane beside it), the click goes instead to the centre of the
#'   target clipped to its containers, or to its UI Automation clickable point, whichever a hit
#'   test first shows reaches the target.
#' @param expect_name Optional character scalar. For a mouse click, the element's name is read
#'   again after it is scrolled into view, just before the click; if it is not `expect_name`,
#'   the click stops with an error of class `winrpa_stale_element`. Use it when clicking an
#'   element found earlier in a virtualizing list or grid: scrolling, sorting or a refresh can
#'   leave a held element dead (an empty rectangle, a placeholder name) or, in lists that
#'   recycle their item containers, showing another row.
#'
#' @return Invisibly returns `target` for pipe chaining.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' wins <- rpa_windows()
#' nrow(wins)
rpa_click <- function(target,
                      button = c("left", "right", "middle"),
                      clicks = 1L,
                      method = c("auto", "invoke", "mouse"),
                      expect_name = NULL) {
  assert_element(target)
  if (!is.null(expect_name) && (!is.character(expect_name) || length(expect_name) != 1L || is.na(expect_name))) {
    rlang::abort("'expect_name' must be NULL or a single string.")
  }
  button <- match.arg(button)
  method <- match.arg(method)
  if (!is.numeric(clicks) || length(clicks) != 1L || is.na(clicks) || clicks < 1) {
    rlang::abort("'clicks' must be a positive integer.")
  }
  clicks_int <- as.integer(clicks)
  rpa_session_check()
  check_uipi(target)

  if (method == "invoke") {
    if (!isTRUE(cpp_uia_invoke(target$ptr, action_timeout_ms()))) {
      warn_action_pending("rpa_click()")
    }
    return(invisible(target))
  }

  info <- cpp_uia_element_info(target$ptr)
  if (method == "auto" && button == "left" && clicks_int == 1L && is.null(expect_name) &&
      "Invoke" %in% info$patterns &&
      !identical(info$control_type, "ListItem") &&
      !identical(info$control_type, "DataItem") &&
      !identical(info$control_type, "TreeItem")) {
    invoked <- tryCatch(
      {
        if (!isTRUE(cpp_uia_invoke(target$ptr, action_timeout_ms()))) {
          warn_action_pending("rpa_click()")
        }
        TRUE
      },
      error = function(e) FALSE
    )
    if (invoked) {
      return(invisible(target))
    }
  }

  scrolled <- tryCatch(
    {
      cpp_uia_scroll_into_view(target$ptr, FALSE)
      TRUE
    },
    error = function(e) FALSE
  )
  if (isTRUE(scrolled)) {
    # Wait for the scroll's layout pass: a virtualizing list moves the row after
    # ScrollIntoView returns, so read the rectangle until two reads agree.
    prev <- NULL
    for (i in seq_len(20L)) {
      Sys.sleep(0.03)
      info <- cpp_uia_element_info(target$ptr)
      rect <- c(info$left, info$top, info$right, info$bottom)
      if (!is.null(prev) && identical(rect, prev)) break
      prev <- rect
    }
  }
  if (!is.null(expect_name) && !identical(info$name, expect_name)) {
    rlang::abort(
      sprintf(paste0(
        "The element now reads \"%s\", not \"%s\": it was found before the list scrolled, ",
        "sorted or refreshed and no longer stands for that item. Find it again."),
        info$name, expect_name),
      class = "winrpa_stale_element", found = info$name, expected = expect_name
    )
  }
  if (info$right <= info$left || info$bottom <= info$top) {
    rlang::abort("Target element has an empty bounding rectangle and cannot be clicked.")
  }
  rect <- c(info$left, info$top, info$right, info$bottom)
  screen <- virtual_screen_rect()
  vis <- if (is.null(screen)) rect else visible_rect(rect, screen)
  if (is.null(vis)) {
    rlang::abort(
      sprintf(paste0(
        "\"%s\" (%s) is off the screen: its rectangle (%d, %d)-(%d, %d) lies outside the screen ",
        "area (%d, %d)-(%d, %d), and a mouse click there would land on the screen's edge. Its ",
        "window extends past the screen; move or resize the window, or use method = \"invoke\"."),
        info$name, info$control_type, rect[[1L]], rect[[2L]], rect[[3L]], rect[[4L]],
        screen[[1L]], screen[[2L]], screen[[3L]], screen[[4L]]),
      class = "winrpa_click_offscreen", rect = rect, screen = screen
    )
  }
  cx <- as.integer((vis[[1L]] + vis[[3L]]) %/% 2L)
  cy <- as.integer((vis[[2L]] + vis[[4L]]) %/% 2L)
  pt <- click_point(target, cx, cy, screen)
  cx <- pt[[1L]]
  cy <- pt[[2L]]
  cover <- click_cover(info, cx, cy)
  if (!is.null(cover)) {
    # Another app's window (a system prompt, a toast, a chat window) is on top of the click
    # point. Bring the target's window forward once; if it is still covered, stop rather than
    # click whatever is on top.
    try(cpp_uia_window_focus(target$ptr), silent = TRUE)
    Sys.sleep(0.15)
    cover <- click_cover(info, cx, cy)
    if (!is.null(cover)) {
      if (identical(cover$class_name, "Shell_SystemDim")) {
        rlang::abort(
          sprintf(paste0(
            "Click point (%d, %d) is behind a Windows system prompt (a firewall, UAC or ",
            "Windows Security dialog has dimmed the screen). Answer that prompt, then try again."),
            cx, cy),
          class = "winrpa_click_covered", cover = cover
        )
      }
      rlang::abort(
        sprintf(paste0(
          "Click point (%d, %d) is covered by another window: \"%s\" (class %s, pid %d). ",
          "The target belongs to pid %d. Close or move that window and try again, use ",
          "method = \"invoke\", or set options(winrpa.click_hit_test = FALSE) to click anyway."),
          cx, cy, cover$title, cover$class_name, as.integer(cover$pid), as.integer(info$pid)),
        class = "winrpa_click_covered", cover = cover
      )
    }
  }
  cpp_mouse_click(cx, cy, button, clicks_int, TRUE)
  invisible(target)
}

# The window under (x, y) when it belongs to a process other than the target's, else NULL.
# UWP hosts (ApplicationFrameWindow) and the shell's own surfaces are not counted as covering.
# Nor is a window whose chain from the hit child up to its root includes the target's process:
# that is the target's own content embedded in another app's window (WebView2, CEF), where the
# element belongs to msedgewebview2.exe but the top-level window to the host app.
click_cover <- function(info, x, y) {
  if (isFALSE(getOption("winrpa.click_hit_test", TRUE))) return(NULL)
  pid <- suppressWarnings(as.numeric(info$pid))
  if (length(pid) != 1L || is.na(pid) || pid <= 0) return(NULL)
  hit <- tryCatch(cpp_window_at_point(as.integer(x), as.integer(y)), error = function(e) NULL)
  if (is.null(hit) || !length(hit$pid) || hit$pid <= 0 || hit$pid == pid) return(NULL)
  if (pid %in% hit$chain_pids) return(NULL)
  if (hit$class_name %in% c("ApplicationFrameWindow", "Windows.UI.Core.CoreWindow")) return(NULL)
  hit
}

# The point a mouse click on `target` uses: the centre (cx, cy) of its visible part, unless the
# element under that point is unrelated to the target. A list row wider than its list's visible
# area has its centre under the list's scroll bar or a pane beside the list; the row is then
# clipped to each of its containers in turn, then the target's UIA clickable point is tried, and
# the first point that a hit test shows reaches the target (or a part of it) is used. When none
# does, the centre is kept, as before.
click_point <- function(target, cx, cy, screen) {
  if (isFALSE(getOption("winrpa.click_hit_test", TRUE))) return(c(cx, cy))
  if (is.null(screen)) screen <- c(-1e9, -1e9, 1e9, 1e9)
  hp <- tryCatch(
    cpp_uia_click_point(target$ptr, cx, cy, screen[[1L]], screen[[2L]], screen[[3L]], screen[[4L]]),
    error = function(e) NULL
  )
  if (is.null(hp) || !isTRUE(hp$found)) return(c(cx, cy))
  c(as.integer(round(hp$x)), as.integer(round(hp$y)))
}

# The virtual screen as c(left, top, right, bottom), right and bottom exclusive, in the same
# coordinates as the mouse; NULL if it cannot be read.
virtual_screen_rect <- function() {
  v <- tryCatch(cpp_get_display_metrics()$virtual_desktop, error = function(e) NULL)
  if (is.null(v) || v$virtual_w <= 0L || v$virtual_h <= 0L) return(NULL)
  c(v$virtual_x, v$virtual_y, v$virtual_x + v$virtual_w, v$virtual_y + v$virtual_h)
}

# The part of rectangle `rect` (left, top, right, bottom) inside `screen`, or NULL if none.
visible_rect <- function(rect, screen) {
  out <- c(max(rect[[1L]], screen[[1L]]), max(rect[[2L]], screen[[2L]]),
           min(rect[[3L]], screen[[3L]]), min(rect[[4L]], screen[[4L]]))
  if (out[[3L]] <= out[[1L]] || out[[4L]] <= out[[2L]]) NULL else out
}

# Stop before a mouse action at a point off the screen: normalize_virtual_desktop() would clamp it
# to the nearest edge.
check_point_on_screen <- function(x, y, what = "Point") {
  screen <- virtual_screen_rect()
  if (is.null(screen)) return(invisible(TRUE))
  if (x < screen[[1L]] || y < screen[[2L]] || x >= screen[[3L]] || y >= screen[[4L]]) {
    rlang::abort(
      sprintf(paste0(
        "%s (%d, %d) is off the screen (%d, %d)-(%d, %d); the mouse would be clamped to the ",
        "nearest screen edge and act there instead."),
        what, as.integer(x), as.integer(y), screen[[1L]], screen[[2L]], screen[[3L]], screen[[4L]]),
      class = "winrpa_click_offscreen", point = c(x, y), screen = screen
    )
  }
  invisible(TRUE)
}

#' Type Text Into a UI Element
#'
#' Sets control text via UI Automation `ValuePattern`, sends keyboard input
#' using Unicode (`KEYEVENTF_UNICODE`) or hardware scan codes
#' (`KEYEVENTF_SCANCODE`), or pastes via the clipboard transaction wrapper
#' (`mode = "paste"`). Secret text is never echoed in error messages.
#'
#' @param target A `winrpa_element` object.
#' @param text Character scalar to type.
#' @param mode Input strategy: `"auto"`, `"value"`, `"unicode"`, `"scancode"`,
#'   or `"paste"`.
#' @param delay_ms Non-negative integer delay in milliseconds between
#'   keystrokes (defaults to `5L` to prevent modern WinUI/RichEdit input queue
#'   drops).
#' @param secret Logical scalar; when `TRUE`, masks text from any error
#'   diagnostics and forbids `mode = "paste"`. With `mode = "auto"`, a secret
#'   goes in by `ValuePattern` only when the element says it is a password
#'   control (UIA `IsPassword`); otherwise its content is selected and replaced
#'   by keystrokes. A text box that masks itself (a .NET MAUI password `Entry`
#'   on Windows is a plain `TextBox`) takes `SetValue`, shows the secret in
#'   clear and reads it back unchanged, but the app's own value stays empty,
#'   because it rebuilds the password from keystrokes.
#'
#' @return Invisibly returns `target` for pipe chaining.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' wins <- rpa_windows()
#' nrow(wins)
rpa_type <- function(target,
                     text,
                     mode = c("auto", "value", "unicode", "scancode", "paste"),
                     delay_ms = 5L,
                     secret = FALSE) {
  assert_element(target)
  if (!is.character(text) || length(text) != 1L || is.na(text)) {
    rlang::abort("'text' must be a single non-NA character string.")
  }
  mode <- match.arg(mode)
  if (!is.numeric(delay_ms) || length(delay_ms) != 1L || is.na(delay_ms) || delay_ms < 0) {
    rlang::abort("'delay_ms' must be a non-negative integer.")
  }
  if (!is.logical(secret) || length(secret) != 1L || is.na(secret)) {
    rlang::abort("'secret' must be a single non-NA logical value.")
  }
  if (mode == "paste" && isTRUE(secret)) {
    rlang::abort(
      paste0(
        "mode = 'paste' is not permitted when secret = TRUE ",
        "to avoid exposing secrets to clipboard history."
      )
    )
  }

  rpa_session_check()
  check_uipi(target)

  run_type <- function() {
    if (mode == "value") {
      warn_value_unchanged(cpp_uia_set_value(target$ptr, text), text, secret)
      return(invisible(target))
    }
    if (mode == "paste") {
      cpp_uia_set_focus(target$ptr)
      Sys.sleep(0.05)
      rpa_with_clipboard(
        {
          rpa_key_chord(c("ctrl", "v"))
          Sys.sleep(0.05)
        },
        text = text
      )
      return(invisible(target))
    }
    if (mode == "auto") {
      info <- cpp_uia_element_info(target$ptr)
      if ("Value" %in% info$patterns && isTRUE(secret) &&
          !identical(tryCatch(cpp_uia_is_password(target$ptr), error = function(e) NA_integer_), 1L)) {
        # Not a password control: SetValue would show the secret in clear, and a self-masking
        # text box would not take it (see @param secret). Replace the content by keystrokes.
        cpp_uia_set_focus(target$ptr)
        Sys.sleep(0.05)
        rpa_key_chord(c("ctrl", "a"))
        Sys.sleep(0.03)
        type_keys(text, "unicode", delay_ms)
        return(invisible(target))
      }
      if ("Value" %in% info$patterns) {
        used_value <- tryCatch(
          {
            cpp_uia_set_value(target$ptr, text)
            TRUE
          },
          error = function(e) FALSE
        )
        # Some providers accept SetValue and do nothing (Qt's bridge into Chromium page
        # content, for one). Read the value back where the provider allows it; on a
        # mismatch, replace the field's content by keystrokes instead. A password field
        # refuses the read, and then the SetValue result is all there is to go on.
        if (used_value && value_took(target, text)) {
          return(invisible(target))
        }
        if (used_value) {
          cpp_uia_set_focus(target$ptr)
          Sys.sleep(0.05)
          rpa_key_chord(c("ctrl", "a"))
          Sys.sleep(0.03)
          type_keys(text, "unicode", delay_ms)
          return(invisible(target))
        }
      }
      cpp_uia_set_focus(target$ptr)
      Sys.sleep(0.05)
      type_keys(text, "unicode", delay_ms)
      return(invisible(target))
    }
    cpp_uia_set_focus(target$ptr)
    Sys.sleep(0.05)
    type_keys(text, mode, delay_ms)
    invisible(target)
  }

  if (isTRUE(secret)) {
    tryCatch(
      run_type(),
      error = function(e) {
        if (inherits(e, "winrpa_uipi")) stop(e)   # says nothing about the text
        rlang::abort("Failed to input secret text into target element.")
      }
    )
  } else {
    run_type()
  }
  invisible(target)
}

#' Send a Keyboard Modifier Chord
#'
#' Presses a chord of keys (for example `c("ctrl", "s")`) while guarding all
#' modifier keys with an RAII cleanup scope so modifiers release even if an
#' error or interrupt occurs.
#'
#' @param keys Non-empty character vector of key names.
#' @param use_scancode Logical scalar; if `TRUE`, emit hardware scan codes.
#'
#' @return Invisibly returns `NULL`.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' rpa_is_interactive_desktop()
rpa_key_chord <- function(keys, use_scancode = FALSE) {
  if (!is.character(keys) || length(keys) == 0L || anyNA(keys) || any(!nzchar(keys))) {
    rlang::abort("'keys' must be a non-empty character vector of non-empty key names.")
  }
  if (!is.logical(use_scancode) || length(use_scancode) != 1L || is.na(use_scancode)) {
    rlang::abort("'use_scancode' must be a single non-NA logical value.")
  }
  rpa_session_check()
  check_uipi_foreground()
  cpp_key_chord(keys, isTRUE(use_scancode))
  invisible(NULL)
}

#' Read or Write a Control's Value Pattern
#'
#' Some controls answer a `ValuePattern` write with success and change nothing
#' (a WinForms `DateTimePicker`, for one). `rpa_set_value()` reads the control
#' before and after. When the value is still the old one after half a second, it
#' warns with class `"winrpa_value_unchanged"`: type the value instead. Password
#' fields, and controls whose value cannot be read, are not checked.
#'
#' @param target A `winrpa_element` object.
#' @param value Character scalar to assign via `ValuePattern`.
#' @param secret Logical scalar; when `TRUE`, masks `value` from any error
#'   messages.
#'
#' @return `rpa_get_value()` returns a character scalar; `rpa_set_value()`
#'   invisibly returns `target`.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' wins <- rpa_windows()
#' nrow(wins)
rpa_get_value <- function(target) {
  assert_element(target)
  rpa_session_check()
  cpp_uia_get_value(target$ptr)
}

# A ValuePattern write that succeeded and changed nothing (see cpp_uia_set_value()).
warn_value_unchanged <- function(res, value, secret) {
  if (!isTRUE(res$unchanged)) {
    return(invisible(FALSE))
  }
  rlang::warn(
    c(
      "The control accepted the value but did not change.",
      i = if (!isTRUE(secret)) sprintf("It still reads '%s', not '%s'.", res$shows, value),
      i = "Some controls ignore `ValuePattern`: type the value with `rpa_type()` or `rpa_key_chord()` instead."
    ),
    class = "winrpa_value_unchanged"
  )
  invisible(TRUE)
}

#' @rdname rpa_get_value
#' @export
rpa_set_value <- function(target, value, secret = FALSE) {
  assert_element(target)
  if (!is.character(value) || length(value) != 1L || is.na(value)) {
    rlang::abort("'value' must be a single non-NA character string.")
  }
  if (!is.logical(secret) || length(secret) != 1L || is.na(secret)) {
    rlang::abort("'secret' must be a single non-NA logical value.")
  }
  rpa_session_check()
  check_uipi(target)
  if (isTRUE(secret)) {
    res <- tryCatch(
      cpp_uia_set_value(target$ptr, value),
      error = function(e) {
        rlang::abort("Failed to assign secret value on target element.")
      }
    )
  } else {
    res <- cpp_uia_set_value(target$ptr, value)
  }
  warn_value_unchanged(res, value, secret)
  invisible(target)
}

#' Toggle, Select, Expand, Collapse, or Scroll a UI Element
#'
#' These use UI Automation patterns, which work on background windows. Each
#' waits at most `getOption("winrpa.action_timeout", 2)` seconds and then warns
#' (class `"winrpa_action_pending"`) and carries on: see the "Actions that open
#' a dialog" section of [rpa_click()].
#'
#' @param target A `winrpa_element` object.
#' @param method For `rpa_select()`: `"pattern"` uses `SelectionItemPattern`;
#'   `"mouse"` brings the window to the front and clicks the item; `"auto"`
#'   (the default) clicks tab items that are on screen and uses the pattern for
#'   everything else, because a tab change often opens a validation dialog
#'   and the pattern call does not return until that dialog closes.
#' @param fallback For `rpa_scroll_into_view()`: when the element has no
#'   `ScrollItemPattern`, select it through its MSAA `LegacyIAccessiblePattern`
#'   (`accSelect` with take-focus and take-selection), which makes MSAA-backed
#'   items such as WinForms `DataGridView` cells scroll themselves into view.
#'   This moves keyboard focus and the selection to the element, as a click
#'   would. `FALSE` errors instead.
#'
#' @return `rpa_toggle()` returns the updated toggle state (`"off"`, `"on"`,
#'   `"indeterminate"`, or `"pending"` when the application did not answer in
#'   time); `rpa_scroll_into_view()` invisibly returns `target` with attribute
#'   `"scroll_method"` (`"scroll_item"` or `"legacy_select"`); the other
#'   actions invisibly return `target`.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' wins <- rpa_windows()
#' nrow(wins)
rpa_toggle <- function(target) {
  assert_element(target)
  rpa_session_check()
  check_uipi(target)
  state <- cpp_uia_toggle(target$ptr, action_timeout_ms())
  if (identical(state, "pending")) {
    warn_action_pending("rpa_toggle()")
  }
  state
}

#' @rdname rpa_toggle
#' @export
rpa_select <- function(target, method = c("auto", "pattern", "mouse")) {
  assert_element(target)
  method <- match.arg(method)
  rpa_session_check()
  check_uipi(target)
  if (method == "auto") {
    # Changing tab often runs validation that opens a modal dialog, and the
    # UIA tab-select call only returns once that dialog closes. A mouse click
    # (what a user does) returns at once, so tabs on screen are clicked.
    info <- cpp_uia_element_info(target$ptr)
    on_screen <- isTRUE(info$right > info$left && info$bottom > info$top)
    method <- if (identical(info$control_type, "TabItem") && on_screen) "mouse" else "pattern"
  }
  if (method == "mouse") {
    top <- cpp_uia_top_window(target$ptr)
    if (!is.null(top)) {
      try(cpp_uia_window_focus(top), silent = TRUE)
    }
    rpa_click(target, method = "mouse")
    return(invisible(target))
  }
  if (!isTRUE(cpp_uia_select(target$ptr, action_timeout_ms()))) {
    warn_action_pending("rpa_select()")
  }
  invisible(target)
}

#' @rdname rpa_toggle
#' @export
rpa_expand <- function(target) {
  assert_element(target)
  rpa_session_check()
  check_uipi(target)
  if (!isTRUE(cpp_uia_expand_collapse(target$ptr, TRUE, action_timeout_ms()))) {
    warn_action_pending("rpa_expand()")
  }
  invisible(target)
}

#' @rdname rpa_toggle
#' @export
rpa_collapse <- function(target) {
  assert_element(target)
  rpa_session_check()
  check_uipi(target)
  if (!isTRUE(cpp_uia_expand_collapse(target$ptr, FALSE, action_timeout_ms()))) {
    warn_action_pending("rpa_collapse()")
  }
  invisible(target)
}

#' @rdname rpa_toggle
#' @export
rpa_scroll_into_view <- function(target, fallback = TRUE) {
  assert_element(target)
  if (!is.logical(fallback) || length(fallback) != 1L || is.na(fallback)) {
    stop("'fallback' must be TRUE or FALSE.", call. = FALSE)
  }
  rpa_session_check()
  check_uipi(target)
  attr(target, "scroll_method") <- cpp_uia_scroll_into_view(target$ptr, fallback)
  invisible(target)
}

#' Read or Set a Scroll Position
#'
#' Uses the element's UI Automation `ScrollPattern`, so it works on a
#' background window and needs no mouse. With neither `vertical` nor
#' `horizontal` it only reads the position.
#'
#' This is the way to reach a far row of a virtualizing list whose
#' `ItemContainerPattern` cannot find unrealised items (Uno Platform's Skia
#' renderer, for one) and whose mouse wheel scrolls at most a screenful per
#' event: jump near the row by percent, then find it among the realised rows.
#' The percent is of the scrollable range, so the row at the top of a list of
#' `n` rows with `k` in view is about `percent / 100 * (n - k)`.
#'
#' @param target A `winrpa_element` that supports `ScrollPattern` (a list,
#'   grid, tree or scroll viewer).
#' @param vertical,horizontal Position in percent (0 to 100), or `NULL` to
#'   leave that axis as it is.
#'
#' @return A list with `horizontal` and `vertical` (percent after the call, `NA`
#'   on an axis that cannot scroll), `horizontal_view` and `vertical_view` (the
#'   visible share in percent, as the application reports it), and
#'   `horizontally_scrollable` and `vertically_scrollable`. When the
#'   application does not answer within `getOption("winrpa.action_timeout", 2)`
#'   seconds the call warns (class `"winrpa_action_pending"`) and every value is
#'   `NA`.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' w <- rpa_window("Explorer", regex = TRUE)
#' lst <- rpa_find(w, control_type = "List")
#' rpa_scroll_percent(lst, vertical = 50)
rpa_scroll_percent <- function(target, vertical = NULL, horizontal = NULL) {
  assert_element(target)
  pct <- function(x, nm) {
    if (is.null(x)) return(-1)
    if (!is.numeric(x) || length(x) != 1L || is.na(x) || x < 0 || x > 100) {
      rlang::abort(sprintf("'%s' must be NULL or a single number from 0 to 100.", nm))
    }
    as.numeric(x)
  }
  v <- pct(vertical, "vertical")
  h <- pct(horizontal, "horizontal")
  rpa_session_check()
  check_uipi(target)
  r <- cpp_uia_scroll_percent(target$ptr, h, v, action_timeout_ms())
  if (all(is.na(r))) warn_action_pending("rpa_scroll_percent()")
  axis <- function(x) if (is.na(x) || x < 0) NA_real_ else x
  list(horizontal = axis(r[1]), vertical = axis(r[2]),
       horizontal_view = r[3], vertical_view = r[4],
       horizontally_scrollable = isTRUE(r[5] == 1), vertically_scrollable = isTRUE(r[6] == 1))
}

#' Extract a UI Automation Grid or Table as a Data Frame
#'
#' Reads every row the grid reports through `GridPattern.RowCount`, not only the
#' rows on screen. A virtualizing grid (a WPF `DataGrid`, a WinUI `ListView`)
#' has UIA elements only for the rows in view, so a tree walk sees a slice of
#' the data. `rpa_read_table()` asks for the row a page below the first
#' missing one with `GridPattern.GetItem` (which makes the grid scroll it into
#' view), then reads every realised row and its cells in one batched call with
#' a UIA cache request, and repeats until all rows are read. The grid's scroll
#' position is put back afterwards. If a row cannot be read the call stops with
#' an error rather than return part of the table.
#'
#' A 20,000-row, six-column WPF `DataGrid` reads in about three minutes this
#' way (about 10 ms a row, almost all of it the grid realising rows); a cell by
#' cell read takes several times longer. With WPF's default, non-recycling
#' virtualization it is nearer 18 ms a row, and with grouping about 12 ms. Pass
#' `rows` to read part of a large grid: rows 7000 to 7400 of the same grid take
#' about 6 seconds.
#'
#' A large grid with virtualization turned off is the slow case. WPF finds each
#' next row by listing all of them, so one walk of a 20,000-row grid outlasts UI
#' Automation's timeout. The read then falls back to one cell at a time: rows
#' 7000 to 7400 of such a grid took 24 minutes. Use `rows` for small ranges, or
#' [rpa_grid_cell()] for single cells.
#'
#' Only elements with the `GridItem` pattern count as cells, and rows, group
#' items and column headers never do (UIA answers `GridItem.Row` with 0 for an
#' element without the pattern). A cell that a recycled row still reports with
#' no rectangle is skipped and read again later, and an empty value never
#' replaces text already read for that cell.
#'
#' @param target A `winrpa_element` supporting `GridPattern` (and optionally
#'   `TablePattern` for column headers; without them the grid's `HeaderItem`
#'   children are used).
#' @param rows Optional range of 1-based row numbers to read, such as `1:100`.
#'   Only its smallest and largest values are used. `NULL` reads every row.
#'
#' A WinForms `DataGridView` is read row by row through MSAA, the older
#' accessibility interface, with the attribute `via` set to `"msaa"`. On .NET
#' Framework, `GetItem` ends the application (see [rpa_grid_cell()]); on .NET
#' 10, the walk over the UIA rows took more than 6 minutes for 1,000 rows,
#' where MSAA takes about 3 seconds.
#'
#' @return A `data.frame` containing the table cells as character columns. Its
#'   attributes `via` (`"uia"` or `"msaa"`), `grid_rows` (rows in the grid), `first_row`, `pages` (batched
#'   reads), `single_cells` (cells read one by one) and `ms` (milliseconds
#'   spent in `GetItem` and in the batched reads) describe the read.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' wins <- rpa_windows()
#' nrow(wins)
rpa_read_table <- function(target, rows = NULL) {
  assert_element(target)
  from <- -1L
  to <- -1L
  if (!is.null(rows)) {
    if (!is.numeric(rows) || !length(rows) || anyNA(rows) || any(rows < 1) || any(rows != round(rows))) {
      rlang::abort("'rows' must be NULL or positive whole row numbers.")
    }
    from <- as.integer(min(rows)) - 1L
    to <- as.integer(max(rows))
  }
  rpa_session_check()
  raw_tbl <- cpp_uia_read_table(target$ptr, from, to)
  nrow_n <- as.integer(raw_tbl$count)
  ncol_n <- as.integer(raw_tbl$ncol)
  if (ncol_n <= 0L) {
    return(data.frame(stringsAsFactors = FALSE))
  }

  col_names <- raw_tbl$headers
  if (length(col_names) != ncol_n) {
    col_names <- paste0("V", seq_len(ncol_n))
  } else {
    empty_idx <- !nzchar(col_names)
    col_names[empty_idx] <- paste0("V", which(empty_idx))
  }
  col_names <- make.unique(col_names)

  if (nrow_n <= 0L) {
    cols <- stats::setNames(
      replicate(ncol_n, character(0), simplify = FALSE),
      col_names
    )
    return(as.data.frame(cols, stringsAsFactors = FALSE))
  }

  mat <- matrix(raw_tbl$cells, nrow = nrow_n, ncol = ncol_n, byrow = TRUE)
  cols <- lapply(seq_len(ncol_n), function(j) mat[, j])
  names(cols) <- col_names
  out <- as.data.frame(cols, stringsAsFactors = FALSE)
  attr(out, "grid_rows") <- as.integer(raw_tbl$nrow)
  attr(out, "first_row") <- as.integer(raw_tbl$first) + 1L
  attr(out, "via") <- raw_tbl$via
  attr(out, "pages") <- as.integer(raw_tbl$pages)
  attr(out, "single_cells") <- as.integer(raw_tbl$single)
  attr(out, "ms") <- c(get_item = raw_tbl$ms_getitem, batch = raw_tbl$ms_batch)
  out
}

#' Get One Cell of a Large UI Automation Grid
#'
#' `rpa_grid_cell()` returns the element for one cell of a grid control,
#' fetched directly through UIA `GridPattern.GetItem`. A selector search or tree
#' walk visits every row before it reaches the cell. On a grid with thousands of
#' rows (a WinForms `DataGridView`, a WPF `DataGrid`) that takes seconds.
#' `GetItem` asks the grid for that one cell only. Off-screen rows of a
#' virtualizing grid may have no cell until they are scrolled into view; then
#' the result is `NULL`.
#'
#' A WinForms `DataGridView` on .NET 10 answers `GetItem` for any of 10,000
#' rows at once. On .NET Framework 4.8 that call ends the application with a
#' `StackOverflowException`, so winrpa never makes it there: it recognises such a
#' grid and fetches the cell by row number through MSAA, the older accessibility
#' interface. The element it returns has a value, a position and
#' [rpa_scroll_into_view()], but no `GridItem` pattern. Don't search a large .NET
#' Framework grid with `rpa_find()` or `rpa_find_all()`: with 10,000 rows, that
#' ends the application too.
#'
#' `rpa_grid_info()` returns the row and column counts and the column headers
#' without reading any cells.
#'
#' @param target A `winrpa_element` supporting `GridPattern` (the grid itself,
#'   not a row or cell).
#' @param row 1-based row number, not counting the header row.
#' @param column 1-based column number, or a column header name (matched
#'   exactly against `rpa_grid_info(target)$headers`).
#'
#' @return `rpa_grid_cell()` returns a `winrpa_element`, or `NULL` if the grid
#'   has no such cell. Read it with [rpa_get_value()]; bring it into view with
#'   [rpa_scroll_into_view()]. `rpa_grid_info()` returns a list with `nrow`,
#'   `ncol` and `headers`.
#' @seealso [rpa_read_table()] to read every cell.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' w <- rpa_window("Orders")
#' grid <- rpa_find(w, control_type = "DataGrid")
#' rpa_grid_info(grid)$nrow
#' cell <- rpa_grid_cell(grid, 9973, "Order no.")
#' rpa_get_value(cell)
rpa_grid_cell <- function(target, row, column) {
  assert_element(target)
  if (!is.numeric(row) || length(row) != 1L || is.na(row) || row < 1 || row != round(row)) {
    rlang::abort("'row' must be a single positive whole number.")
  }
  rpa_session_check()
  col <- if (is.character(column) && length(column) == 1L && !is.na(column)) {
    headers <- cpp_uia_grid_info(target$ptr)$headers
    j <- match(column, headers)
    if (is.na(j)) {
      rlang::abort(sprintf(
        "No column named '%s'. Headers: %s.", column,
        if (length(headers)) paste0("'", headers, "'", collapse = ", ") else "(none)"
      ))
    }
    j
  } else if (is.numeric(column) && length(column) == 1L && !is.na(column) &&
             column >= 1 && column == round(column)) {
    column
  } else {
    rlang::abort("'column' must be a single positive whole number or a header name.")
  }
  as_winrpa_element(cpp_uia_grid_cell(target$ptr, as.integer(row) - 1L, as.integer(col) - 1L))
}

#' @rdname rpa_grid_cell
#' @export
rpa_grid_info <- function(target) {
  assert_element(target)
  rpa_session_check()
  info <- cpp_uia_grid_info(target$ptr)
  list(nrow = as.integer(info$nrow), ncol = as.integer(info$ncol), headers = as.character(info$headers))
}

#' Move, Click, Scroll, or Query the Desktop Mouse Cursor
#'
#' Performs VirtualDesk-aware mouse movement and clicks across multi-monitor
#' setups, including monitors with negative coordinates.
#'
#' @param x,y Integer screen pixel coordinates. For `rpa_mouse_click()`, omit
#'   both to click at the current cursor location. A point outside the screen
#'   stops with an error of class `winrpa_click_offscreen`: mouse input is
#'   clamped to the screen, so the pointer would stop at the nearest edge.
#' @param button Mouse button (`"left"`, `"right"`, or `"middle"`).
#' @param clicks Positive integer click count.
#' @param delta Wheel scroll delta (typically multiples of `120` or `-120`).
#' @param horizontal Logical scalar; if `TRUE`, emit horizontal wheel scroll.
#'
#' @return `rpa_mouse_position()` returns a named integer vector `c(x, y)`;
#'   `rpa_mouse_move()`, `rpa_mouse_click()`, and `rpa_mouse_scroll()` invisibly
#'   return `NULL`.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' rpa_mouse_position()
rpa_mouse_move <- function(x, y) {
  if (!is.numeric(x) || length(x) != 1L || is.na(x) ||
      !is.numeric(y) || length(y) != 1L || is.na(y)) {
    rlang::abort("'x' and 'y' must be single numeric coordinates.")
  }
  rpa_session_check()
  check_point_on_screen(as.integer(x), as.integer(y), "Mouse position")
  cpp_mouse_move(as.integer(x), as.integer(y))
  invisible(NULL)
}

#' @rdname rpa_mouse_move
#' @export
rpa_mouse_click <- function(x = NULL,
                            y = NULL,
                            button = c("left", "right", "middle"),
                            clicks = 1L) {
  button <- match.arg(button)
  if (!is.numeric(clicks) || length(clicks) != 1L || is.na(clicks) || clicks < 1) {
    rlang::abort("'clicks' must be a positive integer.")
  }
  has_x <- !is.null(x)
  has_y <- !is.null(y)
  if (has_x != has_y) {
    rlang::abort("'x' and 'y' must both be provided or both be NULL.")
  }
  if (has_x && (!is.numeric(x) || length(x) != 1L || is.na(x) ||
                !is.numeric(y) || length(y) != 1L || is.na(y))) {
    rlang::abort("'x' and 'y' must be single numeric coordinates.")
  }

  rpa_session_check()
  if (has_x) check_point_on_screen(as.integer(x), as.integer(y), "Click point")
  check_uipi_point(x, y)
  cpp_mouse_click(
    if (has_x) as.integer(x) else 0L,
    if (has_y) as.integer(y) else 0L,
    button,
    as.integer(clicks),
    has_x
  )
  invisible(NULL)
}

#' Drag the mouse from one point to another
#'
#' Presses `button` at `(x1, y1)`, moves to `(x2, y2)` in `steps`
#' interpolated moves, then releases. Use it for sliders, drag-and-drop,
#' window resizing and text selection, which a move plus a click cannot
#' reproduce. The button is always released, even if the kill-switch
#' (`Ctrl+Alt+F12`) or an interrupt stops the drag midway.
#'
#' @param x1,y1 Start point in screen pixels (VirtualDesk coordinates).
#' @param x2,y2 End point in screen pixels.
#' @param button Mouse button (`"left"`, `"right"`, or `"middle"`).
#' @param steps Number of intermediate moves (at least 1).
#' @param step_ms Pause in milliseconds between moves.
#'
#' @return Invisibly `NULL`.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' rpa_mouse_drag(400, 300, 600, 300)
rpa_mouse_drag <- function(x1, y1, x2, y2,
                           button = c("left", "right", "middle"),
                           steps = 20L,
                           step_ms = 10L) {
  button <- match.arg(button)
  coords <- list(x1 = x1, y1 = y1, x2 = x2, y2 = y2)
  for (nm in names(coords)) {
    v <- coords[[nm]]
    if (!is.numeric(v) || length(v) != 1L || is.na(v)) {
      rlang::abort(sprintf("'%s' must be a single numeric coordinate.", nm))
    }
  }
  if (!is.numeric(steps) || length(steps) != 1L || is.na(steps) || steps < 1) {
    rlang::abort("'steps' must be a positive integer.")
  }
  if (!is.numeric(step_ms) || length(step_ms) != 1L || is.na(step_ms) || step_ms < 0) {
    rlang::abort("'step_ms' must be a non-negative number.")
  }
  rpa_session_check()
  check_point_on_screen(as.integer(x1), as.integer(y1), "Drag start")
  check_point_on_screen(as.integer(x2), as.integer(y2), "Drag end")
  check_uipi_point(x1, y1)
  check_uipi_point(x2, y2)
  cpp_mouse_drag(
    as.integer(x1), as.integer(y1), as.integer(x2), as.integer(y2),
    button, as.integer(steps), as.integer(step_ms)
  )
  invisible(NULL)
}

#' @rdname rpa_mouse_move
#' @export
rpa_mouse_scroll <- function(delta = -120L, horizontal = FALSE) {
  if (!is.numeric(delta) || length(delta) != 1L || is.na(delta)) {
    rlang::abort("'delta' must be a single numeric value.")
  }
  if (!is.logical(horizontal) || length(horizontal) != 1L || is.na(horizontal)) {
    rlang::abort("'horizontal' must be a single non-NA logical value.")
  }
  rpa_session_check()
  check_uipi_point()
  cpp_mouse_scroll(as.integer(delta), isTRUE(horizontal))
  invisible(NULL)
}

#' @rdname rpa_mouse_move
#' @export
rpa_mouse_position <- function() {
  rpa_session_check()
  stats::setNames(cpp_mouse_position(), c("x", "y"))
}

#' Inspect Display Geometry and DPI Awareness
#'
#' Queries virtual screen dimensions, monitor bounds, per-monitor effective DPI,
#' and current thread DPI awareness. `rpa_try_enable_dpi_awareness()` attempts to
#' opt into Per-Monitor V2 awareness while handling `E_ACCESSDENIED` gracefully
#' when the host application manifest already locked process DPI mode.
#'
#' winrpa calls `rpa_try_enable_dpi_awareness()` itself before it reads the screen
#' or records, so the first such call fixes the process's mode: Windows lets a
#' process set it once. Set `options(winrpa.dpi_awareness = )` before that to test
#' another mode.
#'
#' @param mode The process DPI awareness to ask for: `"per_monitor_v2"` (the
#'   default, and the only mode in which winrpa's screen coordinates are physical
#'   pixels on every monitor), `"per_monitor"`, `"system"` or `"unaware"`.
#' @return A named list with display geometry or DPI update status.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' m <- rpa_display_metrics()
#' m$dpi_awareness
rpa_display_metrics <- function() {
  rpa_session_check()
  cpp_get_display_metrics()
}

#' @rdname rpa_display_metrics
#' @export
rpa_try_enable_dpi_awareness <- function(mode = getOption("winrpa.dpi_awareness", "per_monitor_v2")) {
  mode <- match.arg(mode, c("per_monitor_v2", "per_monitor", "system", "unaware"))
  rpa_session_check()
  cpp_try_enable_per_monitor_dpi(mode)
}

#' Manage the Low-Level Keyboard Hook Ring Buffer
#'
#' Starts or stops a dedicated message-loop `WH_KEYBOARD_LL` hook that pushes
#' keystrokes into a lock-free ring buffer, and drains buffered events into R.
#'
#' @return `rpa_hook_start()` and `rpa_hook_stop()` return a logical scalar;
#'   `rpa_hook_drain()` returns a `data.frame` of captured key events.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' rpa_hook_start()
#' rpa_hook_drain()
#' rpa_hook_stop()
rpa_hook_start <- function() {
  rpa_session_check()
  cpp_hook_start()
}

#' @rdname rpa_hook_start
#' @export
rpa_hook_stop <- function() {
  cpp_hook_stop()
}

#' @rdname rpa_hook_start
#' @export
rpa_hook_drain <- function() {
  rpa_session_check()
  cpp_hook_drain()
}

#' Launch a Desktop Application Visibly
#'
#' Starts a desktop application without hiding its main window (unlike
#' `base::system2()`, which defaults to `invisible = TRUE` on Windows and hides
#' GUI windows such as Windows 11 Notepad).
#'
#' An ordinary R session cannot start a program that demands administrator rights. That stops
#' with an error of class `winrpa_elevation_required`; see [rpa_integrity_level()].
#'
#' @param command Character scalar executable name or path.
#' @param args Character vector of command-line arguments.
#' @param wait Logical scalar; whether to wait for the launched process to
#'   exit.
#' @param minimized Logical scalar; whether to launch the window minimized on
#'   Windows.
#' @param invisible Logical scalar; whether to launch without showing a window on
#'   Windows (defaults to `FALSE`).
#' @param env Character vector of `NAME=VALUE` environment variables for the
#'   launched process. On Windows they are set in R's own environment only while
#'   the process is created, then put back, because `base::system2()` does not
#'   apply `env` there: it adds the strings to the command line.
#'
#' @return Invisibly returns the integer status code from `base::system2()`.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' rpa_launch("notepad.exe")
rpa_launch <- function(command,
                       args = character(),
                       wait = FALSE,
                       minimized = FALSE,
                       invisible = FALSE,
                       env = character()) {
  if (!is.character(command) || length(command) != 1L || is.na(command) || !nzchar(command)) {
    rlang::abort("'command' must be a single non-empty character string.")
  }
  if (!is.character(args) || anyNA(args)) {
    rlang::abort("'args' must be a character vector with no NA values.")
  }
  if (!is.logical(wait) || length(wait) != 1L || is.na(wait)) {
    rlang::abort("'wait' must be a single non-NA logical value.")
  }
  if (!is.logical(minimized) || length(minimized) != 1L || is.na(minimized)) {
    rlang::abort("'minimized' must be a single non-NA logical value.")
  }
  if (!is.logical(invisible) || length(invisible) != 1L || is.na(invisible)) {
    rlang::abort("'invisible' must be a single non-NA logical value.")
  }
  if (!is.character(env) || anyNA(env)) {
    rlang::abort("'env' must be a character vector with no NA values.")
  }

  rpa_session_check()
  status <- if (.Platform$OS.type == "windows") {
    # system2() pastes 'env' into the command line on Windows, where the program would get
    # "NAME=VALUE" as an argument. The child copies R's environment when it is created, so set
    # the variables for that moment and put the old values back afterwards.
    restore <- set_launch_env(env)
    on.exit(restore(), add = TRUE)
    withCallingHandlers(
      system2(
        command = command,
        args = args,
        wait = wait,
        minimized = minimized,
        invisible = invisible
      ),
      warning = function(w) {
        if (launch_needs_admin(command)) abort_needs_admin(command)
      }
    )
  } else {
    system2(command = command, args = args, env = env, wait = wait)
  }
  invisible(status)
}

# Whether Windows refused to start `command` because its manifest demands administrator rights.
launch_needs_admin <- function(command) {
  path <- unname(Sys.which(command))
  if (!nzchar(path)) path <- command
  tryCatch(cpp_needs_elevation(enc2utf8(path)), error = function(e) FALSE)
}

abort_needs_admin <- function(command) {
  rlang::abort(
    c(sprintf("'%s' needs administrator rights and was not started.", command),
      i = "Windows does not let an ordinary R session start it.",
      i = "Start R with \"Run as administrator\", or start the program yourself and approve the Windows prompt (R then still cannot drive it, see `rpa_integrity_level()`)."),
    class = "winrpa_elevation_required"
  )
}

# Sets "NAME=VALUE" variables in R's environment and returns a function that puts back the
# values they had (unsetting those that were not set).
set_launch_env <- function(env) {
  if (!length(env)) return(function() invisible())
  eq <- regexpr("=", env, fixed = TRUE)
  if (any(eq < 2L)) rlang::abort("'env' entries must look like NAME=VALUE.")
  nm <- substr(env, 1L, eq - 1L)
  val <- substr(env, eq + 1L, nchar(env))
  old <- Sys.getenv(nm, unset = NA_character_, names = TRUE)
  do.call(Sys.setenv, as.list(stats::setNames(val, nm)))
  function() {
    gone <- is.na(old)
    if (any(gone)) Sys.unsetenv(nm[gone])
    if (any(!gone)) do.call(Sys.setenv, as.list(stats::setNames(old[!gone], nm[!gone])))
    invisible()
  }
}

#' Focus, Resize, or Close a Desktop Window
#'
#' Brings a target window (or UI Automation element exposing a native `HWND`) to
#' the foreground (`rpa_window_focus()`), or changes its visual state between
#' maximized, minimized, restored, and closed via UIA `WindowPattern` with a
#' Win32 `HWND` fallback.
#'
#' @param target A `winrpa_element` object representing a window or control.
#'
#' @return `rpa_window_focus()`, `rpa_window_maximize()`,
#'   `rpa_window_minimize()`, and `rpa_window_restore()` invisibly return
#'   `target` for pipe chaining; `rpa_window_close()` invisibly returns `NULL`.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' wins <- rpa_windows()
#' if (nrow(wins) > 0L) {
#'   w <- rpa_window(pid = wins$pid[1L])
#'   rpa_window_focus(w)
#' }
rpa_window_focus <- function(target) {
  assert_element(target)
  rpa_session_check()
  check_uipi(target)
  cpp_uia_window_focus(target$ptr)
  invisible(target)
}

#' @rdname rpa_window_focus
#' @export
rpa_window_maximize <- function(target) {
  assert_element(target)
  rpa_session_check()
  check_uipi(target)
  cpp_uia_window_state(target$ptr, "maximize")
  invisible(target)
}

#' @rdname rpa_window_focus
#' @export
rpa_window_minimize <- function(target) {
  assert_element(target)
  rpa_session_check()
  check_uipi(target)
  cpp_uia_window_state(target$ptr, "minimize")
  invisible(target)
}

#' @rdname rpa_window_focus
#' @export
rpa_window_restore <- function(target) {
  assert_element(target)
  rpa_session_check()
  check_uipi(target)
  cpp_uia_window_state(target$ptr, "restore")
  invisible(target)
}

#' @rdname rpa_window_focus
#' @export
rpa_window_close <- function(target) {
  assert_element(target)
  rpa_session_check()
  check_uipi(target)
  cpp_uia_window_state(target$ptr, "close")
  invisible(NULL)
}

# Checks the shape of a background-message target without touching Windows, so
# a bad argument is reported as such on every platform.
check_bg_target <- function(target) {
  if (inherits(target, "winrpa_element")) return(invisible(TRUE))
  if (is.character(target) && length(target) == 1L && !is.na(target) &&
      grepl("^(0[xX])?[0-9a-fA-F]+$", trimws(target))) {
    return(invisible(TRUE))
  }
  rlang::abort("'target' must be a 'winrpa_element' object or a hexadecimal HWND string.")
}

resolve_bg_hwnd <- function(target) {
  check_bg_target(target)
  if (inherits(target, "winrpa_element")) {
    info <- cpp_uia_element_info(target$ptr)
    if (!nzchar(info$hwnd)) {
      rlang::abort("Target winrpa_element does not expose a native HWND.")
    }
    check_uipi_hwnd(info$hwnd)
    return(list(hwnd = info$hwnd, info = info))
  }
  check_uipi_hwnd(trimws(target))
  list(hwnd = trimws(target), info = NULL)
}

#' Post Non-Stealing Click or Text Messages to a Background Win32 Control
#'
#' Sends Win32 window messages (`WM_LBUTTONDOWN`/`WM_LBUTTONUP`,
#' `WM_RBUTTONDOWN`/`WM_RBUTTONUP`, or `WM_CHAR`) directly to a control's `HWND`
#' via `PostMessageW()` without moving the user's physical mouse cursor or
#' stealing foreground window focus. Note that on standard Win32 controls,
#' `rpa_post_click()` and `rpa_post_text()` work on occluded or unfocused windows
#' while a Windows session is unlocked; for locked screens or modern web pages,
#' prefer `rpa_web_*()` headless browser automation.
#'
#' @param target A `winrpa_element` exposing a native `HWND`, or a hexadecimal
#'   `hwnd` string.
#' @param button Mouse button to simulate (`"left"` or `"right"`).
#' @param x,y Optional integer screen coordinates; when `NULL` and `target` is a
#'   `winrpa_element`, clicks the element's bounding center (or client center
#'   for a raw `hwnd`).
#' @param text Character scalar to stream via `WM_CHAR`.
#' @param secret Logical scalar; when `TRUE`, masks `text` from error
#'   diagnostics.
#'
#' @return Invisibly returns `target` for pipe chaining.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' wins <- rpa_windows()
#' nrow(wins)
rpa_post_click <- function(target,
                           button = c("left", "right"),
                           x = NULL,
                           y = NULL) {
  button <- match.arg(button)
  has_x <- !is.null(x)
  has_y <- !is.null(y)
  if (has_x != has_y) {
    rlang::abort("'x' and 'y' must both be provided or both be NULL.")
  }
  if (has_x && (!is.numeric(x) || length(x) != 1L || is.na(x) ||
                !is.numeric(y) || length(y) != 1L || is.na(y))) {
    rlang::abort("'x' and 'y' must be single numeric coordinates.")
  }

  check_bg_target(target)
  rpa_session_check(require_interactive = FALSE)
  resolved <- resolve_bg_hwnd(target)

  if (has_x) {
    px <- as.integer(x)
    py <- as.integer(y)
    use_screen <- TRUE
  } else if (!is.null(resolved$info)) {
    info <- resolved$info
    if (info$right <= info$left || info$bottom <= info$top) {
      rlang::abort("Target element has an empty bounding rectangle.")
    }
    px <- as.integer((info$left + info$right) %/% 2L)
    py <- as.integer((info$top + info$bottom) %/% 2L)
    use_screen <- TRUE
  } else {
    px <- 0L
    py <- 0L
    use_screen <- FALSE
  }

  cpp_post_click(resolved$hwnd, px, py, button, use_screen)
  invisible(target)
}

#' @rdname rpa_post_click
#' @export
rpa_post_text <- function(target, text, secret = FALSE) {
  if (!is.character(text) || length(text) != 1L || is.na(text)) {
    rlang::abort("'text' must be a single non-NA character string.")
  }
  if (!is.logical(secret) || length(secret) != 1L || is.na(secret)) {
    rlang::abort("'secret' must be a single non-NA logical value.")
  }
  check_bg_target(target)
  rpa_session_check(require_interactive = FALSE)
  resolved <- resolve_bg_hwnd(target)
  run_post <- function() cpp_post_text(resolved$hwnd, text)
  if (isTRUE(secret)) {
    tryCatch(
      run_post(),
      error = function(e) {
        rlang::abort("Failed to post secret text to target window.")
      }
    )
  } else {
    run_post()
  }
  invisible(target)
}

# Milliseconds a UIA pattern action may block before winrpa treats it as
# delivered (the target is most likely showing a modal dialog).
action_timeout_ms <- function() {
  t <- getOption("winrpa.action_timeout", 2)
  if (!is.numeric(t) || length(t) != 1L || is.na(t) || t <= 0) {
    rlang::abort("Option 'winrpa.action_timeout' must be a positive number of seconds.")
  }
  as.integer(ceiling(t * 1000))
}

warn_action_pending <- function(what) {
  rlang::warn(
    c(
      sprintf(
        "%s did not finish within %s s; carrying on.",
        what, format(action_timeout_ms() / 1000)
      ),
      i = "The application is probably showing a modal dialog.",
      i = paste(
        "Until that dialog closes, UI Automation calls into the application from",
        "this R session can stall. Use `method = \"mouse\"` for steps that open dialogs."
      )
    ),
    class = "winrpa_action_pending"
  )
}

#' Find an Item in a Virtualizing List, Tree or Grid
#'
#' Finds an item through UIA `ItemContainerPattern.FindItemByProperty`, which
#' also reaches items that are virtualized: off screen, with no element in the
#' UIA tree, so [rpa_find()] cannot see them. The item is then realised
#' (`VirtualizedItemPattern.Realize`) and scrolled into view
#' (`ScrollItemPattern.ScrollIntoView`), ready to click.
#'
#' The match is exact on the item's own property. In WPF an item's name is its
#' data object's `ToString()`, so in many apps every row has the same name (the
#' class name) and only [rpa_grid_cell()] with a row number can reach a given
#' row.
#'
#' @param container A `winrpa_element` supporting `ItemContainerPattern`: the
#'   list, tree or grid (not a row).
#' @param value The value to match.
#' @param property `"name"`, `"automation_id"` or `"class_name"`.
#' @param realize If `TRUE` (default), realise the item and scroll it into view.
#' @param settle Seconds to wait, after realising, for the item to be laid out
#'   (a non-empty rectangle). A freshly realised WPF row has no rectangle and no
#'   cells for about 0.1 s, and the cells of a recycled row briefly still name
#'   the previous item. Use `0` not to wait.
#'
#' @return A `winrpa_element`, or `NULL` when no item matches. Its attribute
#'   `how` says what was done: `"found"`, `"found+realized"`,
#'   `"found+realized+scrolled"`.
#' @seealso [rpa_click()] with `expect_name` to click it safely later.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' w <- rpa_window("Orders")
#' grid <- rpa_find(w, control_type = "DataGrid")
#' row <- rpa_find_item(grid, "ORD-007342")
#' rpa_click(row)
rpa_find_item <- function(container, value, property = c("name", "automation_id", "class_name"),
                          realize = TRUE, settle = 2) {
  assert_element(container)
  property <- match.arg(property)
  if (!is.character(value) || length(value) != 1L || is.na(value)) {
    rlang::abort("'value' must be a single string.")
  }
  if (!is.logical(realize) || length(realize) != 1L || is.na(realize)) {
    rlang::abort("'realize' must be TRUE or FALSE.")
  }
  if (!is.numeric(settle) || length(settle) != 1L || is.na(settle) || settle < 0) {
    rlang::abort("'settle' must be a number of seconds, 0 or more.")
  }
  rpa_session_check()
  res <- cpp_uia_find_item(container$ptr, property, value, realize)
  if (is.null(res)) return(NULL)
  el <- as_winrpa_element(res$element)
  if (realize && settle > 0) {
    laid_out <- function() {
      i <- tryCatch(cpp_uia_element_info(el$ptr), error = function(e) NULL)
      !is.null(i) && i$right > i$left && i$bottom > i$top
    }
    t0 <- Sys.time()
    while (!laid_out() && as.numeric(Sys.time() - t0, units = "secs") < settle) Sys.sleep(0.03)
    # One more frame: the cells are generated with the row's layout pass.
    Sys.sleep(0.05)
  }
  attr(el, "how") <- res$how
  el
}

# TRUE unless the element's value can be read and differs from what was set. Line endings
# are normalised first (a multi-line edit reports \r\n). A read that fails, as a password
# field's does, counts as taken. So does an empty read of a password control: UIA's Win32
# proxy reads an ES_PASSWORD Edit of another process as "" (WM_GETTEXT returns nothing)
# instead of failing. Treating that as "not taken" made rpa_type() type the secret again
# after SetValue, and a legacy Edit (a VB6 TextBox) has no Ctrl+A to select the first copy.
value_took <- function(target, text) {
  got <- tryCatch(cpp_uia_get_value(target$ptr), error = function(e) NULL)
  if (is.null(got)) return(TRUE)
  if (!nzchar(got) && nzchar(text) &&
      identical(tryCatch(cpp_uia_is_password(target$ptr), error = function(e) NA_integer_), 1L)) {
    return(TRUE)
  }
  norm <- function(s) gsub("\r\n?", "\n", s)
  identical(norm(got), norm(text))
}
