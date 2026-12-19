test_that("rpa_selector validates inputs and formats cleanly", {
  sel <- rpa_selector(
    name = "Save",
    automation_id = "btnSave",
    control_type = "Button",
    class_name = "Button",
    regex = TRUE
  )
  expect_s3_class(sel, "winrpa_selector")
  fmt <- format(sel)
  expect_type(fmt, "character")
  expect_match(fmt, "Save")
  expect_match(fmt, "btnSave")
  expect_match(fmt, "Button")

  printed <- NULL
  capture.output({
    printed <- print(sel)
  })
  expect_identical(printed, sel)

  expect_error(rpa_selector(regex = "yes"), "logical")
  expect_error(rpa_selector(name = 123), "character")
})

test_that("rpa_wait_for handles immediate, delayed, timeout, abort, and debug capture", {
  on.exit(rpa_reset_abort(), add = TRUE)
  rpa_reset_abort()

  expect_equal(
    rpa_wait_for(function() "ready", timeout = 0.5, interval = 0.01, label = "immediate"),
    "ready"
  )

  state <- new.env(parent = emptyenv())
  state$attempts <- 0L
  delayed <- rpa_wait_for(
    function() {
      state$attempts <- state$attempts + 1L
      if (state$attempts >= 3L) 42L else NULL
    },
    timeout = 1.0,
    interval = 0.01,
    label = "delayed counter"
  )
  expect_equal(delayed, 42L)
  expect_equal(state$attempts, 3L)

  debug_dir <- tempfile("winrpa_debug_")
  dir.create(debug_dir, recursive = TRUE)
  on.exit(unlink(debug_dir, recursive = TRUE), add = TRUE)
  old_opt <- options(winrpa.debug_dir = debug_dir)
  on.exit(options(old_opt), add = TRUE)

  expect_error(
    rpa_wait_for(function() FALSE, timeout = 0.05, interval = 0.01, label = "missing button"),
    "missing button"
  )
  artifacts <- list.files(debug_dir, full.names = TRUE)
  expect_true(length(artifacts) >= 1L)
  expect_true(any(grepl("\\.log$", artifacts)))

  winrpa:::cpp_trigger_abort()
  expect_error(
    rpa_wait_for(function() NULL, timeout = 1.0, interval = 0.01, label = "aborted wait"),
    "abort"
  )
})

test_that("Input and secret validation errors never leak secret strings", {
  secret_val <- "SuperSecretPassw0rd!99"
  err <- tryCatch(
    rpa_type("not-an-element", secret_val, secret = TRUE),
    error = function(e) conditionMessage(e)
  )
  expect_false(grepl(secret_val, err, fixed = TRUE))

  err2 <- tryCatch(
    rpa_set_value("not-an-element", secret_val, secret = TRUE),
    error = function(e) conditionMessage(e)
  )
  expect_false(grepl(secret_val, err2, fixed = TRUE))

  expect_error(rpa_mouse_click(button = "invalid_button"))
  expect_error(rpa_mouse_click(clicks = 0L), "clicks")
  expect_error(rpa_key_chord(character(0)), "non-empty")
  expect_error(rpa_key_chord(c("ctrl", "")), "non-empty")
  expect_error(rpa_click("not-an-element"), "winrpa_element")
})

test_that("rpa_launch defaults to visible launch and validates arguments", {
  fmls <- formals(rpa_launch)
  expect_identical(fmls$wait, FALSE)
  expect_identical(fmls$minimized, FALSE)
  expect_identical(fmls$invisible, FALSE)

  expect_error(rpa_launch(""), "command")
  expect_error(rpa_launch(NA_character_), "command")
  expect_error(rpa_launch(123), "command")
  expect_error(rpa_launch("notepad.exe", args = c("a", NA_character_)), "args")
  expect_error(rpa_launch("notepad.exe", wait = "no"), "wait")
  expect_error(rpa_launch("notepad.exe", minimized = NA), "minimized")
  expect_error(rpa_launch("notepad.exe", invisible = 1L), "invisible")
  expect_error(rpa_launch("notepad.exe", env = 123), "env")
})

test_that("set_launch_env sets variables and puts the old values back", {
  had <- Sys.getenv("WINRPA_T_HAD", unset = NA_character_)
  on.exit(if (is.na(had)) Sys.unsetenv("WINRPA_T_HAD") else Sys.setenv(WINRPA_T_HAD = had), add = TRUE)
  Sys.setenv(WINRPA_T_HAD = "before")
  Sys.unsetenv("WINRPA_T_NEW")

  restore <- set_launch_env(c("WINRPA_T_HAD=a=b c", "WINRPA_T_NEW=new"))
  expect_identical(Sys.getenv("WINRPA_T_HAD"), "a=b c")
  expect_identical(Sys.getenv("WINRPA_T_NEW"), "new")
  restore()
  expect_identical(Sys.getenv("WINRPA_T_HAD"), "before")
  expect_true(is.na(Sys.getenv("WINRPA_T_NEW", unset = NA_character_)))

  expect_error(set_launch_env("=x"), "NAME=VALUE")
  expect_error(set_launch_env("NOEQUALS"), "NAME=VALUE")
})

test_that("rpa_launch passes env to the child on Windows and leaves R's environment as it was", {
  skip_on_cran()
  skip_if_not(.Platform$OS.type == "windows")
  skip_if_not(isTRUE(tryCatch({ winrpa:::rpa_session_check(); TRUE }, error = function(e) FALSE)),
              "no interactive desktop session")
  out <- tempfile(fileext = ".txt")
  on.exit(unlink(out), add = TRUE)
  Sys.unsetenv("WINRPA_T_CHILD")
  rpa_launch("cmd.exe", c("/c", "echo", "[%WINRPA_T_CHILD%]>", shQuote(out, type = "cmd")),
             env = "WINRPA_T_CHILD=from-r", wait = TRUE, invisible = TRUE)
  expect_identical(trimws(readLines(out, warn = FALSE)), "[from-r]")
  expect_true(is.na(Sys.getenv("WINRPA_T_CHILD", unset = NA_character_)))
})

test_that("rpa_type defaults to 5ms pacing, supports paste mode, and blocks paste with secret", {
  fmls <- formals(rpa_type)
  expect_identical(fmls$delay_ms, 5L)
  expect_true("paste" %in% eval(fmls$mode))

  fake_elem <- structure(list(ptr = NULL), class = "winrpa_element")
  err <- tryCatch(
    rpa_type(fake_elem, "TopSecret!42", mode = "paste", secret = TRUE),
    error = function(e) conditionMessage(e)
  )
  expect_match(err, "paste")
  expect_match(err, "secret")
  expect_false(grepl("TopSecret!42", err, fixed = TRUE))
})

test_that("rpa_click() scrolls element into view before reading bounding rect and clicking", {
  state <- new.env(parent = emptyenv())
  state$scrolled <- FALSE
  state$clicked <- NULL
  state$info_calls <- 0L
  fake_elem <- structure(list(ptr = NULL), class = "winrpa_element")

  testthat::local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_scroll_into_view = function(ptr, fallback) {
      state$scrolled <- TRUE
      invisible(NULL)
    },
    cpp_uia_element_info = function(ptr) {
      state$info_calls <- state$info_calls + 1L
      if (!state$scrolled) {
        list(left = 100L, top = 1500L, right = 200L, bottom = 1540L, patterns = "ScrollItem")
      } else {
        list(left = 100L, top = 300L, right = 200L, bottom = 340L, patterns = "ScrollItem")
      }
    },
    cpp_mouse_click = function(x, y, button, clicks, move_first) {
      state$clicked <- list(x = x, y = y, button = button, clicks = clicks, move_first = move_first)
      invisible(NULL)
    }
  )

  res <- rpa_click(fake_elem, method = "mouse")
  expect_identical(res, fake_elem)
  expect_true(state$scrolled)
  expect_true(state$info_calls >= 2L)
  expect_equal(state$clicked$x, 150L)
  expect_equal(state$clicked$y, 320L)

  # Subtest B: pre-scroll empty bounding rect becomes valid after ScrollIntoView
  state$scrolled <- FALSE
  state$clicked <- NULL
  testthat::local_mocked_bindings(
    cpp_uia_element_info = function(ptr) {
      if (!state$scrolled) {
        list(left = 0L, top = 0L, right = 0L, bottom = 0L, patterns = "ScrollItem")
      } else {
        list(left = 50L, top = 100L, right = 150L, bottom = 140L, patterns = "ScrollItem")
      }
    }
  )

  rpa_click(fake_elem, method = "mouse")
  expect_equal(state$clicked$x, 100L)
  expect_equal(state$clicked$y, 120L)
})

test_that("rpa_window_* lifecycle helpers validate inputs and dispatch actions", {
  for (fn_name in c(
    "rpa_window_focus",
    "rpa_window_maximize",
    "rpa_window_minimize",
    "rpa_window_restore",
    "rpa_window_close"
  )) {
    expect_true(exists(fn_name, mode = "function"), info = fn_name)
    fn <- get(fn_name, mode = "function")
    expect_error(fn("not-an-element"), "winrpa_element")
  }

  calls <- new.env(parent = emptyenv())
  calls$actions <- character()
  calls$focused <- 0L
  fake_win <- structure(list(ptr = NULL), class = "winrpa_element")

  testthat::local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_window_focus = function(ptr) {
      calls$focused <- calls$focused + 1L
      invisible(NULL)
    },
    cpp_uia_window_state = function(ptr, action) {
      calls$actions <- c(calls$actions, action)
      invisible(NULL)
    }
  )

  expect_identical(rpa_window_focus(fake_win), fake_win)
  expect_identical(rpa_window_maximize(fake_win), fake_win)
  expect_identical(rpa_window_minimize(fake_win), fake_win)
  expect_identical(rpa_window_restore(fake_win), fake_win)
  expect_null(rpa_window_close(fake_win))

  expect_equal(calls$focused, 1L)
  expect_equal(calls$actions, c("maximize", "minimize", "restore", "close"))
})

test_that("rpa_selector(), rpa_find(), and rpa_find_all() support exact matching and max_depth validation", {
  sel <- rpa_selector(name = "OK", exact = TRUE)
  expect_true(isTRUE(sel$exact))
  expect_match(format(sel), "exact=TRUE")
  expect_error(rpa_selector(exact = "yes"), "logical")

  expect_true("exact" %in% names(formals(rpa_find)))
  expect_true("max_depth" %in% names(formals(rpa_find)))
  expect_true("exact" %in% names(formals(rpa_find_all)))
  expect_true("max_depth" %in% names(formals(rpa_find_all)))
  expect_identical(formals(rpa_find)$exact, FALSE)
  expect_null(formals(rpa_find)$max_depth)

  expect_error(rpa_find_all(name = "OK", max_depth = -1L), "max_depth")
  expect_error(rpa_find_all(name = "OK", max_depth = "deep"), "max_depth")
  expect_error(rpa_find_all(name = "OK", max_depth = NA_real_), "max_depth")
  expect_error(rpa_find(name = "OK", exact = "yes"), "logical")
  expect_error(rpa_find(name = "OK", max_depth = -2L), "max_depth")
})

test_that("rpa_element_at() validates its point and passes the control type through", {
  expect_error(rpa_element_at("1", 2), "single finite")
  expect_error(rpa_element_at(1, NA_real_), "single finite")
  expect_error(rpa_element_at(c(1, 2), 3), "single finite")
  expect_error(rpa_element_at(1, Inf), "single finite")
  expect_error(rpa_element_at(1, 2, control_type = ""), "control_type")
  expect_error(rpa_element_at(1, 2, control_type = c("Tab", "Text")), "control_type")

  seen <- new.env(parent = emptyenv())
  local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_element_at = function(x, y, control_type) {
      seen$args <- list(x = x, y = y, control_type = control_type)
      if (identical(control_type, "Tab")) NULL else "ptr"
    }
  )
  el <- rpa_element_at(10L, 20.6)
  expect_s3_class(el, "winrpa_element")
  expect_identical(seen$args, list(x = 10, y = 20.6, control_type = ""))
  expect_null(rpa_element_at(5, 6, control_type = "Tab"))
  expect_identical(seen$args$control_type, "Tab")
})

test_that("rpa_focused() returns the focused element, or NULL when nothing has the focus", {
  ptr <- NULL
  local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_focused = function() ptr
  )
  expect_null(rpa_focused())
  ptr <- "ptr"
  expect_s3_class(rpa_focused(), "winrpa_element")
})

test_that("rpa_set_value() warns when the control keeps its old value, never naming a secret", {
  fake <- structure(list(ptr = "ptr"), class = "winrpa_element")
  res <- list(unchanged = FALSE, shows = "")
  local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_set_value = function(ptr, value) res
  )
  expect_no_warning(rpa_set_value(fake, "2026-06-01"))
  res <- list(unchanged = TRUE, shows = "2025-01-01")
  w <- expect_warning(rpa_set_value(fake, "2026-06-01"), class = "winrpa_value_unchanged")
  expect_match(conditionMessage(w), "still reads '2025-01-01', not '2026-06-01'", fixed = TRUE)
  w <- expect_warning(rpa_set_value(fake, "Hunter2!", secret = TRUE), class = "winrpa_value_unchanged")
  expect_false(grepl("Hunter2!", conditionMessage(w), fixed = TRUE))
  expect_false(grepl("2025-01-01", conditionMessage(w), fixed = TRUE))
  expect_warning(rpa_type(fake, "2026-06-01", mode = "value"), class = "winrpa_value_unchanged")
})

test_that("network idle tolerates requests that stay open once the page is quiet", {
  t0 <- Sys.time()
  local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_cdp_event_state = function(ptr) list(
      connected = TRUE, net_idle_seq = 0, in_flight = 3L,
      ms_since_net_activity = 1000 * as.numeric(difftime(Sys.time(), t0, units = "secs"))
    )
  )
  sess <- structure(list(ptr = "fake"), class = "winrpa_web_session")
  started <- Sys.time()
  expect_invisible(rpa_web_wait_network_idle(sess, stall_ms = 300, timeout = 5))
  expect_lt(as.numeric(difftime(Sys.time(), started, units = "secs")), 3)
  expect_error(
    rpa_web_wait_network_idle(sess, stall_ms = Inf, timeout = 0.3),
    "in_flight = 3"
  )
  expect_error(rpa_web_wait_network_idle(sess, stall_ms = -1), "stall_ms")
})

test_that("rpa_click(method = 'auto') clicks list items instead of invoking them", {
  state <- new.env(parent = emptyenv())
  state$invoked <- 0L
  state$clicked <- NULL
  fake_elem <- structure(list(ptr = NULL), class = "winrpa_element")
  info <- list(
    left = 10L, top = 20L, right = 110L, bottom = 40L,
    control_type = "ListItem", patterns = c("Invoke", "SelectionItem", "ScrollItem")
  )
  testthat::local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_element_info = function(ptr) info,
    cpp_uia_scroll_into_view = function(ptr, fallback) invisible(NULL),
    cpp_uia_invoke = function(ptr, timeout_ms) {
      state$invoked <- state$invoked + 1L
      TRUE
    },
    cpp_mouse_click = function(x, y, button, clicks, move_first) {
      state$clicked <- list(x = x, y = y)
      invisible(NULL)
    }
  )

  # A ListView row: Invoke would activate (open) it, so it is clicked instead.
  rpa_click(fake_elem)
  expect_identical(state$invoked, 0L)
  expect_equal(state$clicked, list(x = 60L, y = 30L))

  for (ct in c("DataItem", "TreeItem")) {
    info$control_type <- ct
    state$clicked <- NULL
    rpa_click(fake_elem)
    expect_identical(state$invoked, 0L)
    expect_false(is.null(state$clicked))
  }

  # A button is still invoked, with the action time limit passed through.
  info$control_type <- "Button"
  state$clicked <- NULL
  rpa_click(fake_elem)
  expect_identical(state$invoked, 1L)
  expect_null(state$clicked)
})

test_that("pattern actions pass the winrpa.action_timeout limit to the native layer", {
  seen <- new.env(parent = emptyenv())
  fake_elem <- structure(list(ptr = NULL), class = "winrpa_element")
  testthat::local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_element_info = function(ptr) {
      list(left = 0L, top = 0L, right = 10L, bottom = 10L, control_type = "ListItem")
    },
    cpp_uia_select = function(ptr, timeout_ms) {
      seen$select <- timeout_ms
      FALSE
    },
    cpp_uia_expand_collapse = function(ptr, expand, timeout_ms) {
      seen$expand <- timeout_ms
      TRUE
    },
    cpp_uia_toggle = function(ptr, timeout_ms) {
      seen$toggle <- timeout_ms
      "pending"
    }
  )

  # cpp_uia_select() returning FALSE means the call is still running.
  expect_warning(res <- rpa_select(fake_elem), class = "winrpa_action_pending")
  expect_identical(res, fake_elem)
  expect_identical(seen$select, 2000L)

  old <- options(winrpa.action_timeout = 0.25)
  on.exit(options(old), add = TRUE)
  rpa_expand(fake_elem)
  expect_identical(seen$expand, 250L)
  expect_warning(state <- rpa_toggle(fake_elem), class = "winrpa_action_pending")
  expect_identical(state, "pending")
  expect_identical(seen$toggle, 250L)

  options(winrpa.action_timeout = -1)
  expect_error(rpa_select(fake_elem), "winrpa.action_timeout")
})

test_that("rpa_select(method = 'auto') clicks tab items that are on screen", {
  state <- new.env(parent = emptyenv())
  state$selected <- 0L
  state$clicked <- NULL
  fake_elem <- structure(list(ptr = NULL), class = "winrpa_element")
  info <- list(left = 10L, top = 10L, right = 90L, bottom = 30L,
               control_type = "TabItem", patterns = c("SelectionItem"))
  testthat::local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_element_info = function(ptr) info,
    cpp_uia_top_window = function(ptr) NULL,
    cpp_uia_scroll_into_view = function(ptr, fallback) invisible(NULL),
    cpp_uia_select = function(ptr, timeout_ms) {
      state$selected <- state$selected + 1L
      TRUE
    },
    cpp_mouse_click = function(x, y, button, clicks, move_first) {
      state$clicked <- list(x = x, y = y)
      invisible(NULL)
    }
  )

  rpa_select(fake_elem)
  expect_identical(state$selected, 0L)
  expect_equal(state$clicked, list(x = 50L, y = 20L))

  # Explicit pattern, or a tab with no on-screen rectangle, uses the pattern.
  state$clicked <- NULL
  rpa_select(fake_elem, method = "pattern")
  info$right <- 0L
  rpa_select(fake_elem)
  expect_identical(state$selected, 2L)
  expect_null(state$clicked)
})

test_that("rpa_grid_cell and rpa_grid_info validate their arguments", {
  expect_error(rpa_grid_cell("grid", 1, 1), "winrpa_element")
  expect_error(rpa_grid_info(list()), "winrpa_element")
  fake <- structure(list(ptr = NULL), class = "winrpa_element")
  expect_error(rpa_grid_cell(fake, 0, 1), "positive whole number")
  expect_error(rpa_grid_cell(fake, 1.5, 1), "positive whole number")
  expect_error(rpa_grid_cell(fake, c(1, 2), 1), "positive whole number")
})

test_that("rpa_scroll_into_view passes fallback through and records the method", {
  seen <- new.env(parent = emptyenv())
  fake_elem <- structure(list(ptr = NULL), class = "winrpa_element")
  testthat::local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_scroll_into_view = function(ptr, fallback) {
      seen$fallback <- fallback
      if (fallback) "legacy_select" else "scroll_item"
    }
  )
  res <- rpa_scroll_into_view(fake_elem)
  expect_true(seen$fallback)
  expect_identical(attr(res, "scroll_method"), "legacy_select")
  res <- rpa_scroll_into_view(fake_elem, fallback = FALSE)
  expect_false(seen$fallback)
  expect_identical(attr(res, "scroll_method"), "scroll_item")
  expect_error(rpa_scroll_into_view(fake_elem, fallback = NA), "TRUE or FALSE")
})

test_that("rpa_find_item validates its arguments and passes them through", {
  fake <- structure(list(ptr = NULL), class = "winrpa_element")
  expect_error(rpa_find_item("grid", "x"), "winrpa_element")
  expect_error(rpa_find_item(fake, c("a", "b")), "single string")
  expect_error(rpa_find_item(fake, NA_character_), "single string")
  expect_error(rpa_find_item(fake, "x", property = "value"), "should be one of")
  expect_error(rpa_find_item(fake, "x", realize = NA), "TRUE or FALSE")
  seen <- new.env(parent = emptyenv())
  testthat::local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_find_item = function(ptr, property, value, realize) {
      seen$args <- list(property, value, realize)
      if (value == "missing") NULL else list(element = NULL, how = "found+realized+scrolled")
    },
    as_winrpa_element = function(ptr) structure(list(ptr = ptr), class = "winrpa_element")
  )
  expect_null(rpa_find_item(fake, "missing"))
  el <- rpa_find_item(fake, "CP-1", property = "automation_id", realize = FALSE)
  expect_identical(seen$args, list("automation_id", "CP-1", FALSE))
  expect_s3_class(el, "winrpa_element")
  expect_identical(attr(el, "how"), "found+realized+scrolled")
})

test_that("rpa_find_item waits for a realised item to be laid out", {
  fake <- structure(list(ptr = NULL), class = "winrpa_element")
  expect_error(rpa_find_item(fake, "x", settle = -1), "0 or more")
  expect_error(rpa_find_item(fake, "x", settle = NA_real_), "0 or more")
  calls <- new.env(parent = emptyenv())
  calls$n <- 0L
  testthat::local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_find_item = function(ptr, property, value, realize) list(element = NULL, how = "found+realized+scrolled"),
    as_winrpa_element = function(ptr) structure(list(ptr = ptr), class = "winrpa_element"),
    # No rectangle on the first two reads (a row WPF has realised but not laid out yet).
    cpp_uia_element_info = function(ptr) {
      calls$n <- calls$n + 1L
      if (calls$n <= 2L) list(left = 0L, top = 0L, right = 0L, bottom = 0L)
      else list(left = 10L, top = 20L, right = 110L, bottom = 39L)
    }
  )
  el <- rpa_find_item(fake, "CP-1")
  expect_identical(calls$n, 3L)
  expect_s3_class(el, "winrpa_element")
  calls$n <- 0L
  rpa_find_item(fake, "CP-1", settle = 0)
  rpa_find_item(fake, "CP-1", realize = FALSE)
  expect_identical(calls$n, 0L)
})

test_that("rpa_read_table turns 1-based rows into a 0-based half-open range", {
  fake <- structure(list(ptr = NULL), class = "winrpa_element")
  expect_error(rpa_read_table(fake, rows = 0:3), "positive whole")
  expect_error(rpa_read_table(fake, rows = 1.5), "positive whole")
  expect_error(rpa_read_table(fake, rows = integer()), "positive whole")
  seen <- new.env(parent = emptyenv())
  testthat::local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_read_table = function(ptr, from, to) {
      seen$range <- c(from, to)
      n <- if (from < 0) 3L else to - from
      list(nrow = 3L, ncol = 2L, first = max(from, 0L), count = n, pages = 1L, single = 0L,
           ms_getitem = 5L, ms_batch = 7L, via = "msaa", headers = c("No", ""),
           cells = as.character(seq_len(2L * n)))
    }
  )
  x <- rpa_read_table(fake)
  expect_identical(seen$range, c(-1L, -1L))
  expect_identical(names(x), c("No", "V2"))
  expect_identical(nrow(x), 3L)
  expect_identical(attr(x, "grid_rows"), 3L)
  expect_identical(attr(x, "ms"), c(get_item = 5L, batch = 7L))
  expect_identical(attr(x, "via"), "msaa")
  x <- rpa_read_table(fake, rows = c(3, 2))
  expect_identical(seen$range, c(1L, 3L))
  expect_identical(nrow(x), 2L)
  expect_identical(attr(x, "first_row"), 2L)
})

test_that("rpa_click(expect_name) refuses an element that now names another row", {
  fake <- structure(list(ptr = NULL), class = "winrpa_element")
  expect_error(rpa_click(fake, expect_name = c("a", "b")), "single string")
  expect_error(rpa_click(fake, expect_name = 1), "single string")
  state <- new.env(parent = emptyenv())
  state$name <- "CP-2025-00005"
  testthat::local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_element_info = function(ptr) list(
      name = state$name, control_type = "Custom", patterns = c("Invoke", "ScrollItem"),
      left = 10L, top = 10L, right = 50L, bottom = 30L, pid = 1L),
    cpp_uia_scroll_into_view = function(ptr, fallback) "scroll_item",
    cpp_uia_invoke = function(...) { state$invoked <- TRUE; TRUE },
    cpp_mouse_click = function(...) { state$clicked <- TRUE; invisible(NULL) }
  )
  op <- options(winrpa.click_hit_test = FALSE)
  on.exit(options(op), add = TRUE)
  state$name <- "Item: CardioSysWpf.ProcRow, Column Display Index: 0"
  err <- tryCatch(rpa_click(fake, expect_name = "CP-2025-00005"), winrpa_stale_element = function(e) e)
  expect_s3_class(err, "winrpa_stale_element")
  expect_identical(err$expected, "CP-2025-00005")
  expect_null(state$clicked)
  expect_null(state$invoked)
  state$name <- "CP-2025-00005"
  rpa_click(fake, expect_name = "CP-2025-00005")
  expect_true(state$clicked)
  expect_null(state$invoked)
})
