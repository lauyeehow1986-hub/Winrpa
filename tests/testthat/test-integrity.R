fake_el <- function() structure(list(ptr = "fake"), class = "winrpa_element")

# R (pid 0) at medium integrity and one other process, 4242, at `rid`. `sent` records every call
# that would have reached the app or the input queue.
mock_levels <- function(rid, blocked = NA, own = 0x2000L) {
  sent <- new.env()
  sent$calls <- character()
  note <- function(what, value = TRUE) function(...) {
    list(...)   # evaluate the arguments, as the native call does
    sent$calls <- c(sent$calls, what)
    invisible(value)
  }
  list(sent = sent, mocks = list(
    rpa_session_check = function(...) invisible(TRUE),
    check_point_on_screen = function(...) invisible(TRUE),
    cpp_process_integrity = function(pid) if (pid == 0) own else rid,
    cpp_message_blocked = function(pid) blocked,
    cpp_uia_pid = function(ptr) 4242L,
    cpp_hwnd_pid = function(hwnd) 4242L,
    cpp_foreground_pid = function() 4242L,
    cpp_window_at_point = function(x, y) list(pid = 4242, hwnd = "0x1", title = "t", class_name = "c",
                                              chain_pids = 4242),
    cpp_mouse_position = function() c(1L, 1L),
    cpp_process_list = function() list(pid = 4242L, parent_pid = 1L, name = "admin-app.exe"),
    cpp_uia_element_info = function(ptr) list(
      name = "w", class_name = "c", control_type = "Edit", pid = 4242L, hwnd = "0x1",
      left = 0L, top = 0L, right = 10L, bottom = 10L, enabled = TRUE, patterns = "Value"),
    cpp_uia_find_elements = function(...) list(),
    cpp_uia_find_window = function(...) NULL,
    cpp_window_pids = function(title, class_name, pid, use_regex) 4242L,
    cpp_uia_invoke = note("invoke"), cpp_uia_set_value = note("set_value", list(unchanged = FALSE)),
    cpp_uia_set_focus = note("set_focus"), cpp_uia_toggle = note("toggle", "on"),
    cpp_uia_select = note("select"), cpp_uia_expand_collapse = note("expand"),
    cpp_uia_scroll_into_view = note("scroll", "ok"), cpp_uia_scroll_percent = note("scroll", rep(1, 6)),
    cpp_uia_window_focus = note("focus"), cpp_uia_window_state = note("state"),
    cpp_type_text = note("type"), cpp_key_chord = note("chord"), cpp_mouse_click = note("click"),
    cpp_mouse_drag = note("drag"), cpp_mouse_scroll = note("wheel"), cpp_post_click = note("post"),
    cpp_post_text = note("post"), cpp_jab_started = note("java"),
    cpp_listview_info = note("listview", list(view = 1L, selected = -1L, top = 0L))
  ))
}

actions <- list(
  click = function() rpa_click(fake_el()),
  click_mouse = function() rpa_click(fake_el(), method = "mouse"),
  type = function() rpa_type(fake_el(), "x"),
  type_secret = function() rpa_type(fake_el(), "hunter2", secret = TRUE),
  set_value = function() rpa_set_value(fake_el(), "x"),
  set_secret = function() rpa_set_value(fake_el(), "hunter2", secret = TRUE),
  toggle = function() rpa_toggle(fake_el()),
  select = function() rpa_select(fake_el(), method = "pattern"),
  expand = function() rpa_expand(fake_el()),
  collapse = function() rpa_collapse(fake_el()),
  scroll_into_view = function() rpa_scroll_into_view(fake_el()),
  scroll_percent = function() rpa_scroll_percent(fake_el(), vertical = 50),
  focus = function() rpa_window_focus(fake_el()),
  maximize = function() rpa_window_maximize(fake_el()),
  minimize = function() rpa_window_minimize(fake_el()),
  restore = function() rpa_window_restore(fake_el()),
  close = function() rpa_window_close(fake_el()),
  chord = function() rpa_key_chord(c("ctrl", "s")),
  point_click = function() rpa_mouse_click(5, 5),
  here_click = function() rpa_mouse_click(),
  drag = function() rpa_mouse_drag(1, 1, 5, 5),
  wheel = function() rpa_mouse_scroll(),
  post_click = function() rpa_post_click(fake_el()),
  post_click_hwnd = function() rpa_post_click("0x1"),
  post_text = function() rpa_post_text(fake_el(), "x"),
  post_secret = function() rpa_post_text("0x1", "hunter2", secret = TRUE),
  listview = function() rpa_listview_info("0x1"),
  java_window = function() rpa_jab_window("0x1"),
  java_element = function() rpa_jab_window(fake_el())
)

test_that("no action is sent to an app at a higher integrity level", {
  for (nm in names(actions)) {
    m <- mock_levels(0x3000L)
    do.call(local_mocked_bindings, m$mocks)
    err <- tryCatch(actions[[nm]](), error = function(e) e)
    expect_s3_class(err, "winrpa_uipi")
    expect_identical(m$sent$calls, character(), info = nm)
    expect_false(grepl("hunter2", conditionMessage(err)), info = nm)
  }
})

test_that("the error names the app, both levels and the way out", {
  do.call(local_mocked_bindings, mock_levels(0x3000L)$mocks)
  err <- expect_error(rpa_set_value(fake_el(), "x"), class = "winrpa_uipi")
  expect_match(conditionMessage(err), "admin-app.exe (pid 4242)", fixed = TRUE)
  expect_match(conditionMessage(err), "administrator", fixed = TRUE)
  expect_equal(err$pid, 4242L)
  expect_equal(err$level, "high")
  expect_equal(err$own_level, "medium")
})

test_that("actions go through at the same or a lower level", {
  for (rid in c(0x1000L, 0x2000L)) {
    m <- mock_levels(rid)
    do.call(local_mocked_bindings, m$mocks)
    rpa_set_value(fake_el(), "x")
    rpa_key_chord("a")
    expect_identical(m$sent$calls, c("set_value", "chord"))
  }
  # R as administrator drives an administrator's app.
  m <- mock_levels(0x3000L, own = 0x3000L)
  do.call(local_mocked_bindings, m$mocks)
  rpa_set_value(fake_el(), "x")
  expect_identical(m$sent$calls, "set_value")
})

test_that("a level that cannot be read blocks only when Windows refuses a message too", {
  # An app started as another account can refuse the level query.
  do.call(local_mocked_bindings, mock_levels(NA_integer_, blocked = 1L)$mocks)
  err <- expect_error(rpa_set_value(fake_el(), "x"), class = "winrpa_uipi")
  expect_true(is.na(err$level))
  for (b in c(0L, NA)) {
    m <- mock_levels(NA_integer_, blocked = b)
    do.call(local_mocked_bindings, m$mocks)
    rpa_set_value(fake_el(), "x")
    expect_identical(m$sent$calls, "set_value")
  }
})

test_that("a target whose process is unknown is not blocked", {
  m <- mock_levels(0x3000L)
  m$mocks$cpp_uia_pid <- function(ptr) stop("stale")
  do.call(local_mocked_bindings, m$mocks)
  rpa_set_value(fake_el(), "x")
  expect_identical(m$sent$calls, "set_value")
})

test_that("typing stops when an administrator's window has taken the foreground", {
  # The target itself is an ordinary app: keystrokes go to whatever is in front.
  m <- mock_levels(0x3000L)
  m$mocks$cpp_uia_pid <- function(ptr) 7L
  m$mocks$cpp_process_integrity <- function(pid) if (pid == 4242L) 0x3000L else 0x2000L
  do.call(local_mocked_bindings, m$mocks)
  expect_error(rpa_type(fake_el(), "x", mode = "unicode"), class = "winrpa_uipi")
  expect_false("type" %in% m$sent$calls)
  err <- expect_error(rpa_type(fake_el(), "hunter2", mode = "unicode", secret = TRUE), class = "winrpa_uipi")
  expect_false(grepl("hunter2", conditionMessage(err)))
})

test_that("a search that finds nothing in such an app says why, at once", {
  do.call(local_mocked_bindings, mock_levels(0x3000L)$mocks)
  err <- expect_error(rpa_find(fake_el(), name = "OK"), class = "winrpa_uipi")
  expect_s3_class(err, "winrpa_not_found")
  t0 <- proc.time()[["elapsed"]]
  expect_error(rpa_wait_find(fake_el(), name = "OK", timeout = 30), class = "winrpa_uipi")
  expect_lt(proc.time()[["elapsed"]] - t0, 5)
  expect_error(rpa_wait_find(fake_el(), name = "OK", timeout = 0.2), class = "winrpa_uipi")

  do.call(local_mocked_bindings, mock_levels(0x2000L)$mocks)
  err <- expect_error(rpa_find(fake_el(), name = "OK"), "No UI element matched")
  expect_false(inherits(err, "winrpa_uipi"))
})

test_that("rpa_integrity_level() names the level of R and of an app", {
  do.call(local_mocked_bindings, mock_levels(0x3000L)$mocks)
  expect_identical(rpa_integrity_level(), "medium")
  expect_identical(rpa_integrity_level(fake_el()), "high")
  expect_identical(rpa_integrity_level(4242), "high")
  expect_error(rpa_integrity_level("a"), "'target'")
  expect_identical(integrity_name(c(0L, 0x1000L, 0x2000L, 0x2100L, 0x3000L, 0x4000L, NA)),
                   c("untrusted", "low", "medium", "medium", "high", "system", NA))
})

test_that("the level of a real process is read from its token", {
  skip_on_cran()
  skip_if_not(.Platform$OS.type == "windows")
  own <- cpp_process_integrity(0)
  expect_identical(cpp_process_integrity(Sys.getpid()), own)
  # whoami prints the same level as the SID S-1-16-<rid>.
  who <- system2(file.path(Sys.getenv("SystemRoot"), "System32", "whoami.exe"), "/groups", stdout = TRUE)
  sid <- regmatches(who, regexpr("S-1-16-[0-9]+", who))
  expect_identical(sprintf("S-1-16-%d", own), sid)
  expect_true(is.na(cpp_process_integrity(2147483644)))
})

test_that("rpa_launch() stops with a classed error when the program needs administrator rights", {
  skip_on_cran()
  skip_if_not(.Platform$OS.type == "windows")
  skip_if(rpa_integrity_level() %in% c("high", "system"), "R runs as administrator")
  # A Windows tool whose manifest says requireAdministrator.
  exe <- file.path(Sys.getenv("SystemRoot"), "System32", "SystemPropertiesAdvanced.exe")
  skip_if_not(isTRUE(cpp_needs_elevation(exe)))
  err <- expect_error(rpa_launch(exe), class = "winrpa_elevation_required")
  expect_match(conditionMessage(err), "SystemPropertiesAdvanced.exe", fixed = TRUE)
  # Any other failure keeps its warning and status 127.
  expect_warning(st <- rpa_launch("no-such-program-winrpa.exe"))
  expect_identical(as.integer(st), 127L)
})

# UI Automation leaves the main window of an administrator's app out of its list; Windows' own
# list has it.
test_that("a window UI Automation hides because of its integrity level is named as the reason", {
  m <- mock_levels(0x3000L)
  do.call(local_mocked_bindings, m$mocks)
  e <- tryCatch(rpa_window("Sign in"), error = identity)
  expect_s3_class(e, "winrpa_uipi")
  expect_s3_class(e, "winrpa_not_found")
  expect_equal(e$pid, 4242L)

  for (args in list(list("Sign in"), list(pid = 4242))) {
    t0 <- proc.time()[["elapsed"]]
    e <- tryCatch(do.call(rpa_wait_window, c(args, timeout = 30)), error = identity)
    expect_s3_class(e, "winrpa_uipi")
    expect_lt(proc.time()[["elapsed"]] - t0, 3)
  }
})

test_that("waiting for a window by class alone goes on past someone else's administrator window", {
  m <- mock_levels(0x3000L)
  polls <- 0
  m$mocks$cpp_uia_find_window <- function(...) {
    polls <<- polls + 1
    if (polls > 14) "ptr" else NULL   # the awaited dialog opens after about 1.4 s
  }
  do.call(local_mocked_bindings, m$mocks)
  expect_s3_class(rpa_wait_window(class_name = "#32770", timeout = 10), "winrpa_element")

  polls <- -1000
  e <- tryCatch(rpa_wait_window(class_name = "#32770", timeout = 0.3), error = identity)
  expect_s3_class(e, "winrpa_uipi")
})

test_that("a window that is missing for another reason keeps the plain errors", {
  m <- mock_levels(0x2000L)
  do.call(local_mocked_bindings, m$mocks)
  e <- tryCatch(rpa_window("Sign in"), error = identity)
  expect_false(inherits(e, "winrpa_uipi"))
  expect_match(conditionMessage(e), "No matching top-level window")
  e <- tryCatch(rpa_wait_window("Sign in", timeout = 0.3), error = identity)
  expect_false(inherits(e, "winrpa_uipi"))
  expect_match(conditionMessage(e), "Timed out")
})

test_that("rpa_find_all() does not call a window empty that it cannot look into", {
  m <- mock_levels(0x3000L)
  do.call(local_mocked_bindings, m$mocks)
  expect_error(rpa_find_all(fake_el(), control_type = "Edit"), class = "winrpa_uipi")
  m <- mock_levels(0x2000L)
  do.call(local_mocked_bindings, m$mocks)
  expect_length(rpa_find_all(fake_el(), control_type = "Edit"), 0L)
})

test_that("Windows' own list is matched like rpa_window() matches", {
  skip_on_cran()
  skip_if_not(.Platform$OS.type == "windows")
  w <- rpa_windows()
  w <- w[nzchar(w$name) & w$pid > 0 & w$right > w$left, ]
  skip_if(!nrow(w))
  expect_true(w$pid[1] %in% cpp_window_pids("", w$class_name[1], 0L, FALSE))
  expect_equal(cpp_window_pids("", "", as.integer(w$pid[1]), FALSE), as.integer(w$pid[1]))
  expect_length(cpp_window_pids("no window has this title 7f3a", "", 0L, FALSE), 0L)
  expect_length(cpp_window_pids("^no window has this title 7f3a$", "", 0L, TRUE), 0L)
})
