# Java Access Bridge (Swing / AWT) -------------------------------------------------------------

#' Drive Java Swing and AWT Windows Through the Java Access Bridge
#'
#' Swing and AWT draw their own controls, so UI Automation sees a Java window as one pane with
#' no children. When the Java Access Bridge (JAB) is enabled, the JVM serves its own
#' accessibility tree, and these functions read and drive it.
#'
#' * `rpa_jab_start()` loads `WindowsAccessBridge-64.dll` (from `dll`, the `WINRPA_JAB_DLL`
#'   environment variable, the system path, `JAVA_HOME`, or a JDK/JRE under Program Files) and
#'   starts a background thread that all bridge calls run on. Called for you by
#'   `rpa_jab_window()`.
#' * `rpa_jab_enabled()` reports the per-user switch (`assistive_technologies` in
#'   `~/.accessibility.properties`, which `jabswitch -enable` writes). A Java app reads it when
#'   it starts, so after changing it the app must be restarted.
#' * `rpa_jab_window()` returns the Java root of a top-level window (a winrpa window element or
#'   an HWND). It fails with a clear message when the window is Java but the bridge is off.
#' * `rpa_jab_tree()` lists the tree as a data frame; `rpa_jab_find()` /
#'   `rpa_jab_wait_find()` / `rpa_jab_find_all()` match on name, role and description.
#'   Containers with more than `max_children` children (a table's cells, long lists) are listed
#'   but not entered: use `rpa_jab_table_cell()` for tables.
#' * `rpa_jab_click()` clicks with the mouse at the element's centre (default) or runs its
#'   first accessible action (`method = "action"`). An action whose handler opens a modal dialog
#'   (for example a button that calls `JOptionPane`) does not return until the dialog is
#'   closed, because the JVM runs it with `invokeAndWait`; the call then times out and the
#'   bridge stays busy until the dialog goes away. Use the mouse for such buttons.
#' * `rpa_jab_set_text()` replaces the text of a text component; `rpa_jab_get_text()` reads
#'   it (or the element's name when it has no text).
#' * `rpa_jab_select()` selects child `index` (0-based) of a page tab list, list or table.
#' * `rpa_jab_table_info()` and `rpa_jab_table_cell()` read a table without walking its cells.
#'
#' @param dll Path to `WindowsAccessBridge-64.dll`, or `NULL` to search for it.
#' @param window A top-level window: a `winrpa_element` from [rpa_window()], or an HWND.
#' @param target,root,table A Java element (`winrpa_jab`).
#' @param name,role,description Match values. `role` is the English role name, such as
#'   `"push button"`, `"text"`, `"page tab"`, `"table"` or `"label"`. `name` also matches the
#'   bridge's virtual name (for an icon-only button, its tooltip).
#' @param regex Treat the match values as regular expressions.
#' @param exact Require whole-string matches (ignored when `regex = TRUE`).
#' @param index Which match to return (1-based) in `rpa_jab_find()`; the child to select
#'   (0-based) in `rpa_jab_select()`.
#' @param visible_only Only match elements whose state includes "showing".
#' @param max_depth,max_nodes,max_children Limits for the tree walk.
#' @param method `"mouse"` or `"action"`, see above.
#' @param text Text to set.
#' @param secret Do not echo `text` in errors.
#' @param clear Clear the current selection before selecting.
#' @param row,column 0-based cell position.
#' @param timeout Seconds to wait for the bridge (or, in `rpa_jab_window()` and
#'   `rpa_jab_wait_find()`, for the window or element to appear).
#' @return `rpa_jab_start()`: a list with `ok`, `dll` and `error`. `rpa_jab_enabled()`: `TRUE` or
#'   `FALSE`. `rpa_jab_tree()`: a data frame, with the elements in attribute `"elements"`.
#'   `rpa_jab_find_all()`: a list of elements. `rpa_jab_info()`, `rpa_jab_table_info()`,
#'   `rpa_jab_table_cell()`: lists. Others: a `winrpa_jab` element or the target, invisibly.
#' @name rpa_jab
#' @examples
#' \dontrun{
#' w <- rpa_window("CardioSys", regex = TRUE)
#' root <- rpa_jab_window(w)
#' box <- rpa_jab_find(root, role = "text", name = "Procedure no.")
#' rpa_jab_set_text(box, "CP-2026-0001")
#' rpa_jab_click(rpa_jab_find(root, role = "push button", name = "Search"))
#' }
NULL

jab_find_dll <- function(dll = NULL) {
  cands <- c(dll, Sys.getenv("WINRPA_JAB_DLL"))
  cands <- cands[nzchar(cands)]
  if (length(cands)) return(cands[[1]])
  sys <- file.path(Sys.getenv("SystemRoot", "C:/Windows"), "System32", "WindowsAccessBridge-64.dll")
  if (file.exists(sys)) return(sys)
  jh <- Sys.getenv("JAVA_HOME")
  if (nzchar(jh) && file.exists(file.path(jh, "bin", "windowsaccessbridge-64.dll"))) {
    return(file.path(jh, "bin", "windowsaccessbridge-64.dll"))
  }
  roots <- unique(c(Sys.getenv("ProgramFiles"), "C:/Program Files"))
  hits <- Sys.glob(file.path(roots, "*", "*", "bin", "windowsaccessbridge-64.dll"))
  if (length(hits)) return(sort(hits, decreasing = TRUE)[[1]])   # newest-looking version first
  "WindowsAccessBridge-64.dll"
}

#' @rdname rpa_jab
#' @export
rpa_jab_start <- function(dll = NULL) {
  rpa_session_check()
  res <- cpp_jab_start(jab_find_dll(dll), 10)
  if (!isTRUE(res$ok)) rlang::abort(res$error)
  invisible(res)
}

#' @rdname rpa_jab
#' @export
rpa_jab_enabled <- function() {
  f <- file.path(Sys.getenv("USERPROFILE", path.expand("~")), ".accessibility.properties")
  if (!file.exists(f)) return(FALSE)
  ln <- readLines(f, warn = FALSE)
  any(grepl("^\\s*assistive_technologies\\s*=.*AccessBridge", ln))
}

# HWNDs come from rpa_windows()/rpa_element_info() as "0x..." strings; accept numbers too.
jab_hwnd <- function(x) {
  h <- if (is.character(x)) suppressWarnings(as.numeric(x)) else x
  if (!is.numeric(h) || length(h) != 1L || is.na(h) || h <= 0) {
    rlang::abort("'window' must be a top-level window element or an HWND.")
  }
  as.numeric(h)
}

jab_el <- function(ptr, scale = 1, origin = c(0, 0)) {
  if (is.null(ptr)) return(NULL)
  structure(list(ptr = ptr), class = "winrpa_jab", scale = scale, origin = origin)
}

jab_inherit <- function(ptr, from) jab_el(ptr, attr(from, "scale"), attr(from, "origin"))

assert_jab <- function(x, arg = "target") {
  if (!inherits(x, "winrpa_jab")) rlang::abort(sprintf("'%s' must be a Java element (winrpa_jab).", arg))
  invisible(x)
}

jab_ensure <- function() {
  if (!cpp_jab_started()) rpa_jab_start()
}

#' @export
print.winrpa_jab <- function(x, ...) {
  i <- tryCatch(cpp_jab_info(x$ptr, 5), error = function(e) NULL)
  if (is.null(i)) {
    cat("<winrpa_jab (gone)>\n")
  } else {
    nm <- if (nzchar(i$name)) i$name else i$virtual_name
    cat(sprintf("<winrpa_jab %s '%s' [%d,%d %dx%d]>\n", i$role, nm, i$left, i$top,
                i$right - i$left, i$bottom - i$top))
  }
  invisible(x)
}

#' @rdname rpa_jab
#' @export
rpa_jab_window <- function(window, timeout = 10) {
  rpa_session_check()
  if (inherits(window, "winrpa_element")) {
    check_uipi(window)
  } else if (is.character(window) && length(window) == 1L && grepl("^0[xX]", window)) {
    check_uipi_hwnd(window)
  }
  hwnd_in <- if (inherits(window, "winrpa_element")) rpa_element_info(window)$hwnd else window
  hwnd <- jab_hwnd(hwnd_in)
  jab_ensure()
  ptr <- NULL
  t0 <- Sys.time()
  repeat {
    if (cpp_jab_is_java_window(hwnd, 5)) ptr <- cpp_jab_from_hwnd(hwnd, 5)
    if (!is.null(ptr) || as.numeric(difftime(Sys.time(), t0, units = "secs")) > timeout) break
    Sys.sleep(0.1)
  }
  if (is.null(ptr)) {
    cls <- tryCatch({
      w <- rpa_windows()
      w$class_name[vapply(w$hwnd, jab_hwnd, 0) == hwnd][1]
    }, error = function(e) NA_character_)
    if (!is.na(cls) && grepl("^SunAwt", cls)) {
      rlang::abort(paste0(
        "This is a Java window (", cls, "), but the Java Access Bridge is not serving it. ",
        if (rpa_jab_enabled()) "The bridge is enabled for this user now; restart the app so it loads it."
        else "Enable the bridge (jabswitch -enable, from the JDK/JRE's bin folder) and restart the app."
      ))
    }
    rlang::abort("Not a Java window, or the Java Access Bridge did not answer for it.")
  }
  # Java reports positions in its own (DPI-scaled) units. Map them to screen pixels by
  # comparing the root's bounds with the window's real ones.
  el <- jab_el(ptr)
  ji <- cpp_jab_info(ptr, 5)
  scale <- 1
  origin <- c(0, 0)
  wi <- tryCatch(if (inherits(window, "winrpa_element")) rpa_element_info(window), error = function(e) NULL)
  jw <- ji$right - ji$left
  if (!is.null(wi) && jw > 0) {
    s <- (wi$right - wi$left) / jw
    if (is.finite(s) && abs(s - 1) > 0.02) {
      scale <- s
      origin <- c(wi$left - ji$left * s, wi$top - ji$top * s)
    }
  }
  jab_el(ptr, scale, origin)
}

#' @rdname rpa_jab
#' @export
rpa_jab_tree <- function(root, max_depth = 30L, max_nodes = 5000L, max_children = 200L, timeout = 30) {
  assert_jab(root, "root")
  w <- cpp_jab_walk(root$ptr, as.integer(max_depth), as.integer(max_nodes), as.integer(max_children), timeout)
  els <- lapply(w$elements, function(p) if (is.null(p)) root else jab_inherit(p, root))
  w$elements <- NULL
  df <- as.data.frame(w, stringsAsFactors = FALSE)
  attr(df, "elements") <- els
  df
}

jab_match <- function(x, want, regex, exact) {
  if (is.null(want)) return(rep(TRUE, length(x)))
  if (regex) grepl(want, x, perl = TRUE) else if (exact) x == want else grepl(want, x, fixed = TRUE)
}

#' @rdname rpa_jab
#' @export
rpa_jab_find_all <- function(root, name = NULL, role = NULL, description = NULL, regex = FALSE,
                             exact = TRUE, visible_only = TRUE, max_depth = 30L, max_children = 200L,
                             timeout = 30) {
  tr <- rpa_jab_tree(root, max_depth = max_depth, max_children = max_children, timeout = timeout)
  ok <- (jab_match(tr$name, name, regex, exact) | jab_match(tr$virtual_name, name, regex, exact)) &
    jab_match(tr$role, role, regex, TRUE) & jab_match(tr$description, description, regex, exact)
  if (visible_only) ok <- ok & grepl("showing", tr$states, fixed = TRUE)
  attr(tr, "elements")[which(ok)]
}

#' @rdname rpa_jab
#' @export
rpa_jab_find <- function(root, name = NULL, role = NULL, description = NULL, regex = FALSE,
                         exact = TRUE, index = 1L, visible_only = TRUE, max_depth = 30L,
                         max_children = 200L, timeout = 30) {
  hits <- rpa_jab_find_all(root, name, role, description, regex, exact, visible_only, max_depth,
                           max_children, timeout)
  if (length(hits) < index) {
    what <- paste(c(if (!is.null(role)) sprintf("role '%s'", role), if (!is.null(name)) sprintf("name '%s'", name),
                    if (!is.null(description)) sprintf("description '%s'", description)), collapse = ", ")
    rlang::abort(sprintf("No Java element with %s was found.", if (nzchar(what)) what else "those criteria"),
                 class = "winrpa_not_found")
  }
  hits[[index]]
}

#' @rdname rpa_jab
#' @export
rpa_jab_wait_find <- function(root, name = NULL, role = NULL, description = NULL, regex = FALSE,
                              exact = TRUE, visible_only = TRUE, timeout = 10) {
  out <- NULL
  rpa_wait_for(function() {
    out <<- tryCatch(rpa_jab_find(root, name, role, description, regex, exact, 1L, visible_only),
                     winrpa_not_found = function(e) NULL)
    if (is.null(out)) NULL else TRUE
  }, timeout = timeout, interval = 0.1, label = sprintf("Java element %s", paste(c(role, name, description), collapse = " ")))
  out
}

#' @rdname rpa_jab
#' @export
rpa_jab_info <- function(target, timeout = 5) {
  assert_jab(target)
  cpp_jab_info(target$ptr, timeout)
}

#' @rdname rpa_jab
#' @export
rpa_jab_click <- function(target, method = c("mouse", "action"), timeout = 5) {
  assert_jab(target)
  method <- match.arg(method)
  if (method == "action") {
    if (!cpp_jab_do_action(target$ptr, "", timeout)) rlang::abort("The Java element has no action to run.")
    return(invisible(target))
  }
  i <- cpp_jab_info(target$ptr, timeout)
  if (i$right <= i$left || i$bottom <= i$top) rlang::abort("The Java element has no area on screen to click.")
  s <- attr(target, "scale") %||% 1
  o <- attr(target, "origin") %||% c(0, 0)
  rpa_mouse_click(o[1] + s * (i$left + i$right) / 2, o[2] + s * (i$top + i$bottom) / 2)
  invisible(target)
}

#' @rdname rpa_jab
#' @export
rpa_jab_set_text <- function(target, text, secret = FALSE, timeout = 5) {
  assert_jab(target)
  if (!is.character(text) || length(text) != 1L || is.na(text)) rlang::abort("'text' must be a single string.")
  if (!cpp_jab_set_text(target$ptr, text, timeout)) {
    rlang::abort(if (secret) "Could not set the text." else sprintf("Could not set the text to '%s'.", text))
  }
  invisible(target)
}

#' @rdname rpa_jab
#' @export
rpa_jab_get_text <- function(target, timeout = 5) {
  i <- rpa_jab_info(target, timeout)
  if (nzchar(i$text) || grepl("text", i$role, fixed = TRUE)) i$text else i$name
}

#' @rdname rpa_jab
#' @export
rpa_jab_focus <- function(target, timeout = 5) {
  assert_jab(target)
  cpp_jab_focus(target$ptr, timeout)
  invisible(target)
}

#' @rdname rpa_jab
#' @export
rpa_jab_select <- function(target, index, clear = TRUE, timeout = 5) {
  assert_jab(target)
  cpp_jab_select_child(target$ptr, as.integer(index), isTRUE(clear), timeout)
  invisible(target)
}

#' @rdname rpa_jab
#' @export
rpa_jab_table_info <- function(target, timeout = 5) {
  assert_jab(target)
  r <- cpp_jab_table_info(target$ptr, timeout)
  r$table <- jab_inherit(r$table, target)
  r
}

#' @rdname rpa_jab
#' @export
rpa_jab_table_cell <- function(table, row, column, timeout = 5) {
  assert_jab(table, "table")
  if (is.null(attr(table, "jab_table"))) {
    ti <- rpa_jab_table_info(table, timeout)
    t <- ti$table
  } else {
    t <- table
  }
  r <- cpp_jab_table_cell(t$ptr, as.integer(row), as.integer(column), timeout)
  r$element <- jab_inherit(r$element, table)
  r
}
