fake_element <- function() structure(list(ptr = NULL), class = "winrpa_element")

test_that("rpa_scroll_percent validates its arguments before touching UIA", {
  el <- fake_element()
  expect_error(rpa_scroll_percent(list(), vertical = 10), "winrpa_element")
  expect_error(rpa_scroll_percent(el, vertical = -1), "0 to 100")
  expect_error(rpa_scroll_percent(el, vertical = 101), "0 to 100")
  expect_error(rpa_scroll_percent(el, vertical = c(1, 2)), "0 to 100")
  expect_error(rpa_scroll_percent(el, horizontal = NA_real_), "0 to 100")
  expect_error(rpa_scroll_percent(el, vertical = "50"), "0 to 100")
})

test_that("rpa_scroll_percent passes -1 for an axis left alone and names the read-back", {
  seen <- NULL
  local_mocked_bindings(
    rpa_session_check = function() invisible(TRUE),
    cpp_uia_scroll_percent = function(ptr, h, v, timeout_ms) {
      seen <<- c(h = h, v = v)
      c(-1, 36.7, 100, 4.5, 0, 1)
    }
  )
  r <- rpa_scroll_percent(fake_element(), vertical = 36.7)
  expect_identical(seen, c(h = -1, v = 36.7))
  expect_identical(r$horizontal, NA_real_)
  expect_equal(r$vertical, 36.7)
  expect_equal(r$vertical_view, 4.5)
  expect_false(r$horizontally_scrollable)
  expect_true(r$vertically_scrollable)

  rpa_scroll_percent(fake_element())
  expect_identical(seen, c(h = -1, v = -1))
})

test_that("rpa_scroll_percent warns when the application does not answer in time", {
  local_mocked_bindings(
    rpa_session_check = function() invisible(TRUE),
    cpp_uia_scroll_percent = function(ptr, h, v, timeout_ms) rep(NA_real_, 6)
  )
  expect_warning(r <- rpa_scroll_percent(fake_element(), vertical = 50), class = "winrpa_action_pending")
  expect_true(is.na(r$vertical))
})
