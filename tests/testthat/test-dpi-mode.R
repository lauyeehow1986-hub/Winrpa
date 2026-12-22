test_that("rpa_try_enable_dpi_awareness() rejects an unknown mode before touching the process", {
  expect_error(rpa_try_enable_dpi_awareness("bogus"), "should be one of")
  old <- options(winrpa.dpi_awareness = "nope")
  on.exit(options(old), add = TRUE)
  expect_error(rpa_try_enable_dpi_awareness(), "should be one of")
})

test_that("visible_rect() clips a rectangle to the screen, or returns NULL when none is on it", {
  screen <- c(0, 0, 1920, 1080)
  expect_equal(visible_rect(c(100, 100, 200, 150), screen), c(100, 100, 200, 150))
  # A menu bar above the screen (the WPF window at 175% in E1): nothing to click.
  expect_null(visible_rect(c(60, -26, 1040, -8), screen))
  # Half above the top edge: the on-screen half.
  expect_equal(visible_rect(c(10, -20, 50, 20), screen), c(10, 0, 50, 20))
  expect_null(visible_rect(c(1920, 10, 1990, 40), screen))
})

test_that("a mouse click or drag at a point off the screen stops with winrpa_click_offscreen", {
  skip_on_os(c("mac", "linux", "solaris"))
  expect_error(rpa_mouse_click(-1e6, -1e6), class = "winrpa_click_offscreen")
  expect_error(rpa_mouse_move(-1e6, 10), class = "winrpa_click_offscreen")
  expect_error(rpa_mouse_drag(-1e6, 10, 10, 10), class = "winrpa_click_offscreen")
})

test_that("OCR of a scaled window maps between screen and capture pixels", {
  # A DPI-unaware window at 125%: 1250 x 850 on screen at (100, 50), drawn at 1000 x 680.
  win <- list(left = 100, top = 50, right = 1350, bottom = 900, factor = 1.25)
  expect_equal(window_capture_region(c(100, 50, 1250, 850), win), c(0L, 0L, 1000L, 680L))
  expect_equal(window_capture_region(c(225, 175, 125, 25), win), c(100L, 100L, 100L, 20L))
  expect_error(window_capture_region(c(2000, 2000, 10, 10), win), "outside its window")
  res <- list(x = c(100, 0), y = c(100, 0), width = c(40, 8), height = c(16, 8))
  out <- window_boxes_to_screen(res, win)
  expect_equal(out$x, c(225, 100))
  expect_equal(out$y, c(175, 50))
  expect_equal(out$width, c(50, 10))
  expect_equal(out$height, c(20, 10))
})
