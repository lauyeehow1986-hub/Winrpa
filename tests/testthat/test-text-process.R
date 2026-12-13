# Headless checks for the terminal-screen reader and the process tree: the parts that turn what
# a TextPattern returns into rows and pixel cells, and that walk a process table. The live
# reads are exercised by the stress suite (stress/R/tui.R) in conhost and Windows Terminal.

test_that("one console-host range splits into rows on the first rectangle's grid", {
  # conhost: the whole screen in one range, CRLF between rows, one rectangle.
  res <- list(text = list("User ID   \r\nPassword  \r\n"), rects = list(c(10, 20, 80, 16)))
  s <- winrpa:::text_split_ranges(res)
  expect_equal(s$text, c("User ID   ", "Password  "))
  expect_equal(s$row, 1:2)
  expect_equal(s$top, c(20, 36))
  expect_equal(s$left, c(10, 10))
  expect_equal(attr(s, "text"), "User ID   \nPassword  ")
})

test_that("per-row ranges keep their own rectangles", {
  # Windows Terminal: a range per row, each with its rectangle.
  res <- list(text = list("abc", "defg\r\n"),
              rects = list(c(0, 0, 27, 19), c(0, 19, 36, 19)))
  s <- winrpa:::text_split_ranges(res)
  expect_equal(s$text, c("abc", "defg"))
  expect_equal(s$width, c(27, 36))
  expect_equal(s$top, c(0, 19))
})

test_that("a range split into as many rows as it has rectangles pairs them", {
  res <- list(text = list("ab\r\ncd"), rects = list(c(0, 0, 16, 16, 0, 16, 16, 16)))
  s <- winrpa:::text_split_ranges(res)
  expect_equal(s$top, c(0, 16))
})

test_that("an empty read gives an empty frame", {
  s <- winrpa:::text_split_ranges(list(text = list(), rects = list()))
  expect_equal(nrow(s), 0L)
  expect_named(s, c("row", "text", "left", "top", "width", "height"))
})

test_that("a character cell maps to the centre of its pixels", {
  lines <- data.frame(row = 1:2, text = c("0123456789", "abcdefghij"), left = 100, top = c(0, 16),
                      width = 80, height = 16)
  xy <- winrpa:::text_cell_xy(lines, 2L, 3)
  expect_equal(xy$x, 120)   # 100 + (3 - 0.5) * 8
  expect_equal(xy$y, 24)
})

test_that("rpa_text_find finds every match and centres on it", {
  lines <- data.frame(row = 1:2, text = c("Log in    Cancel", "  Log in"), left = 0, top = c(0, 16),
                      width = 160, height = 16)
  hits <- rpa_text_find(NULL, "Log in", lines = lines)
  expect_equal(hits$row, 1:2)
  expect_equal(hits$col, c(1L, 3L))
  # Row 1 is 16 cells of 10 px: "Log in" spans columns 1-6, centre column 3.5 -> 30 px.
  expect_equal(hits$x[1], 30)
  none <- rpa_text_find(NULL, "Missing", lines = lines)
  expect_equal(nrow(none), 0L)
  expect_error(rpa_text_find(NULL, "", lines = lines), "non-empty")
})

test_that("rpa_process_descendants walks the tree with depths", {
  procs <- data.frame(
    pid = c(10, 20, 30, 40, 50, 60),
    parent_pid = c(1, 10, 20, 10, 99, 30),
    name = c("conhost.exe", "python.exe", "python.exe", "OpenConsole.exe", "other.exe", "child.exe"),
    stringsAsFactors = FALSE
  )
  d <- rpa_process_descendants(10, procs)
  expect_setequal(d$pid, c(20, 30, 40, 60))
  expect_equal(d$depth[d$pid == 20], 1L)
  expect_equal(d$depth[d$pid == 30], 2L)
  expect_equal(d$depth[d$pid == 60], 3L)
  # The deepest python.exe is the real interpreter under the venv launcher.
  py <- d[d$name == "python.exe", ]
  expect_equal(py$pid[which.max(py$depth)], 30)
  expect_equal(nrow(rpa_process_descendants(50, procs)), 0L)
})

test_that("rpa_process_descendants stops on a parent-id cycle", {
  # A reused PID can make a process look like its own ancestor.
  procs <- data.frame(pid = c(1, 2), parent_pid = c(2, 1), name = c("a", "b"), stringsAsFactors = FALSE)
  d <- rpa_process_descendants(1, procs)
  expect_equal(d$pid, 2)
  expect_error(rpa_process_descendants("x", procs), "single process id")
})
