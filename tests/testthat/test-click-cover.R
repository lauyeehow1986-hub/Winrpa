test_that("click_cover() ignores the target's own windows and reports another app's", {
  info <- list(pid = 100)
  hit <- function(pid, cls = "#32770", title = "Windows Security") {
    function(x, y) list(pid = pid, hwnd = "0x1", title = title, class_name = cls)
  }

  local_mocked_bindings(cpp_window_at_point = hit(100))
  expect_null(click_cover(info, 10, 10))

  local_mocked_bindings(cpp_window_at_point = hit(200))
  cover <- click_cover(info, 10, 10)
  expect_equal(cover$pid, 200)
  expect_equal(cover$title, "Windows Security")

  # UWP frame host windows sit over the app's own content and must not count.
  local_mocked_bindings(cpp_window_at_point = hit(200, cls = "ApplicationFrameWindow"))
  expect_null(click_cover(info, 10, 10))

  # Unknown target pid, or the check turned off: no hit test.
  local_mocked_bindings(cpp_window_at_point = hit(200))
  expect_null(click_cover(list(pid = 0), 10, 10))
  op <- options(winrpa.click_hit_test = FALSE)
  on.exit(options(op), add = TRUE)
  expect_null(click_cover(info, 10, 10))
})

test_that("click_cover() treats a failed hit test as not covered", {
  local_mocked_bindings(cpp_window_at_point = function(x, y) stop("no window"))
  expect_null(click_cover(list(pid = 100), 10, 10))
})

test_that("click_cover() reports the system-prompt dimming layer", {
  local_mocked_bindings(cpp_window_at_point = function(x, y)
    list(pid = 300, hwnd = "0x2", title = "", class_name = "Shell_SystemDim"))
  expect_equal(click_cover(list(pid = 100), 1, 1)$class_name, "Shell_SystemDim")
})
