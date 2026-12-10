mk_flow <- function(engine, action, target, value = NA_character_, ts = NA_real_,
                    secret_key = NA_character_, opts = NULL, wait = 0) {
  f <- rpa_flow(data.frame(
    engine = engine, action = action, value = value, ts = ts,
    secret_key = secret_key, wait = wait, stringsAsFactors = FALSE
  ))
  f$target <- target
  if (!is.null(opts)) f$opts <- opts
  f
}

notepad <- list(title = "Untitled - Notepad", class_name = "Notepad")

test_that("flow_merge interleaves by time, recomputes pauses and renumbers secrets", {
  d <- mk_flow(
    "desktop", c("window", "type", "type_secret"),
    list(notepad, list(control_type = "Document"), list(automation_id = "pwd")),
    value = c(NA, "hello", NA), ts = c(1000, 1000, 9000),
    secret_key = c(NA, NA, "WINRPA_SECRET"), wait = c(0.5, 0.5, 8),
    opts = list(list(focus = TRUE), list(), list(secret_context = "Login - App"))
  )
  w <- mk_flow(
    "web", c("goto", "type_secret", "click"),
    list(list(), list(css = "#pw"), list(css = "#go")),
    value = c("https://example.org", NA, NA), ts = c(500, 3000, 4000),
    secret_key = c(NA, "WINRPA_SECRET", NA),
    opts = list(list(), list(secret_context = "example.org"), list())
  )
  m <- flow_merge(d, w)
  expect_s3_class(m, "winrpa_flow")
  expect_equal(m$engine, c("web", "desktop", "desktop", "web", "web", "desktop"))
  expect_equal(m$action, c("goto", "window", "type", "type_secret", "click", "type_secret"))
  # Window row and its first step share a timestamp, so both keep the pause.
  expect_equal(m$wait, c(0, 0.5, 0.5, 2, 1, 5))
  expect_setequal(attr(m, "engine"), c("desktop", "web"))
  # The web and desktop passwords no longer share WINRPA_SECRET.
  keys <- m$secret_key[!is.na(m$secret_key)]
  expect_equal(keys, c("WINRPA_SECRET", "WINRPA_SECRET_2"))
})

test_that("mixed flows re-find and re-focus the desktop window after browser steps", {
  f <- mk_flow(
    c("desktop", "desktop", "web", "web", "desktop", "desktop"),
    c("window", "type", "goto", "click", "type", "key"),
    list(notepad, list(control_type = "Document"), list(), list(css = "#dl"),
         list(control_type = "Document"), list()),
    value = c(NA, "before", "https://example.org", NA, "after", "ctrl+s"),
    opts = list(list(focus = TRUE), list(), list(), list(), list(), list(chord = c("ctrl", "s")))
  )
  lines <- rpa_flow_emit(f)
  expect_silent(parse(text = lines))
  win_lines <- which(startsWith(lines, "win <- rpa_wait_window("))
  expect_length(win_lines, 2L)
  web_click <- which(startsWith(lines, "rpa_web_click(sess"))
  expect_true(win_lines[2L] > web_click)
  expect_true(lines[win_lines[2L] + 1L] == "rpa_window_focus(win)")
  # The element is looked up again (and waited for) after the refocus.
  expect_true(any(grepl("^el_2 <- rpa_wait_find\\(win", lines)))
  # Setup covers both engines and the browser is closed at the end.
  expect_true("rpa_enable_killswitch()" %in% lines)
  expect_true(any(startsWith(lines, "sess <- rpa_web_launch(")))
  expect_identical(lines[length(lines)], "rpa_web_close(sess)")
})

test_that("hybrid_recording aligns the boot clock to wall-clock time, across a tick wrap", {
  tick0 <- 2^32 - 1000 # GetTickCount() about to wrap
  epoch0 <- 1.7e12
  d <- mk_flow(
    "desktop", c("window", "type"),
    list(notepad, list(control_type = "Document")),
    value = c(NA, "report done"),
    ts = c(4000, 4000), # 5000 ms after the anchor, past the wrap
    opts = list(list(focus = TRUE), list())
  )
  w <- mk_flow(
    "web", c("goto", "click"),
    list(list(), list(css = "#export")),
    value = c("https://example.org/reports", NA),
    ts = c(0, epoch0 + 2000), # start page has ts 0
    opts = list(list(), list(wait_navigation = FALSE))
  )
  desk <- structure(list(script = character(), flow = d, events = data.frame(), mode = "desktop"),
                    class = "winrpa_recording")
  web <- structure(list(script = character(), flow = w, events = data.frame(kind = "click"), mode = "web"),
                   class = "winrpa_recording")
  sess <- structure(list(browser = "edge", pid = 4242L), class = "winrpa_web_session")

  rec <- hybrid_recording(desk, web, list(tick0 = tick0, epoch0 = epoch0), sess)
  expect_s3_class(rec, "winrpa_recording")
  expect_identical(rec$mode, "hybrid")
  expect_equal(rec$flow$engine, c("web", "web", "desktop", "desktop"))
  expect_equal(rec$flow$ts, c(epoch0, epoch0 + 2000, epoch0 + 5000, epoch0 + 5000))
  expect_equal(rec$web_events$kind, "click")
  expect_silent(parse(text = rec$script))
  expect_true(any(grepl("rpa_web_goto(sess, \"https://example.org/reports\")", rec$script, fixed = TRUE)))
  expect_true(any(grepl("rpa_type(el_1, \"report done\")", rec$script, fixed = TRUE)))
  expect_output(print(rec), "mode=hybrid", fixed = TRUE)

  # The flow can still be parameterised and looped like any other.
  p <- rpa_flow_parameterize(rec$flow, c(note = "report done"))
  loop <- rpa_flow_emit(p, data = "jobs.csv", on_error = "skip")
  expect_silent(parse(text = loop))
  expect_true(any(grepl("row$note", loop, fixed = TRUE)))
})

test_that("desktop events in the recorded browser window are dropped", {
  ev <- data.frame(
    kind = c("mouse_down", "mouse_up", "mouse_down", "mouse_up"),
    timestamp_ms = c(100, 140, 300, 340),
    x = 200L, y = 150L, rel_x = 20L, rel_y = 30L,
    button = "left",
    win_title = c("Portal - Edge", "Portal - Edge", "Untitled - Notepad", "Untitled - Notepad"),
    win_class = c("Chrome_WidgetWin_1", "Chrome_WidgetWin_1", "Notepad", "Notepad"),
    win_pid = c(4242L, 4242L, 777L, 777L),
    el_pid = c(4242L, 4242L, 777L, 777L),
    el_automation_id = c("", "", "SaveBtn", "SaveBtn"),
    el_control_type = c("Pane", "Pane", "Button", "Button"),
    stringsAsFactors = FALSE
  )
  rec <- rpa_record_emit(ev, ignore_self = FALSE, ignore_pids = 4242L)
  expect_false(any(grepl("Edge", rec$script, fixed = TRUE)))
  expect_true(any(grepl("Notepad", rec$script, fixed = TRUE)))
  expect_true(all(rec$events$win_pid == 777L))
})

test_that("Electron sessions get an Electron launch line and validated inputs", {
  app <- structure(
    list(browser = "electron", exe = "C:\\Apps\\Tool\\tool.exe", launch_args = c("--lang", "en")),
    class = "winrpa_web_session"
  )
  expect_identical(
    web_launch_line(app),
    "sess <- rpa_electron_launch(\"C:\\\\Apps\\\\Tool\\\\tool.exe\", args = c(\"--lang\", \"en\"))"
  )
  expect_identical(web_launch_line(), "sess <- rpa_web_launch(browser = \"auto\", headless = FALSE)")
  attached <- structure(list(browser = "electron", owns_browser = FALSE, host = "127.0.0.1", port = 9233L),
                        class = "winrpa_web_session")
  expect_identical(web_launch_line(attached), "sess <- rpa_web_connect(port = 9233L)")
  attached$host <- "10.0.0.5"
  expect_identical(web_launch_line(attached), "sess <- rpa_web_connect(port = 9233L, host = \"10.0.0.5\")")

  f <- mk_flow("web", "click", list(list(css = "#ok")))
  attr(f, "web_launch") <- web_launch_line(app)
  lines <- rpa_flow_emit(f)
  expect_true(any(startsWith(lines, "sess <- rpa_electron_launch(")))
  expect_false(any(startsWith(lines, "sess <- rpa_web_launch(")))
  # The launch line survives re-validation (rpa_flow()) of the flow.
  expect_identical(attr(rpa_flow(f), "web_launch"), web_launch_line(app))

  expect_error(rpa_electron_launch(file.path(tempdir(), "no-such-app.exe")), "does not exist")
  expect_error(rpa_electron_launch(tempdir()), "does not exist")
  expect_error(rpa_record_start(web = "not a session"), "winrpa_web_session")
})

test_that("cpp_tick_count returns the boot clock", {
  t1 <- cpp_tick_count()
  expect_type(t1, "double")
  if (.Platform$OS.type == "windows") {
    expect_gt(t1, 0)
    expect_lt(t1, 2^32)
  }
})
