test_that("value_took trusts SetValue only when the read-back agrees or cannot be read", {
  el <- list(ptr = NULL)
  local_mocked_bindings(cpp_uia_get_value = function(ptr) "cardio1")
  expect_true(value_took(el, "cardio1"))
  expect_false(value_took(el, "cardio2"))

  local_mocked_bindings(cpp_uia_get_value = function(ptr) "", cpp_uia_is_password = function(ptr) 0L)
  expect_false(value_took(el, "cardio1"))           # provider ignored SetValue

  # The Win32 proxy reads a password Edit as "" instead of failing: that read says nothing.
  local_mocked_bindings(cpp_uia_get_value = function(ptr) "", cpp_uia_is_password = function(ptr) 1L)
  expect_true(value_took(el, "secret"))
  local_mocked_bindings(cpp_uia_get_value = function(ptr) "", cpp_uia_is_password = function(ptr) stop("no"))
  expect_false(value_took(el, "cardio1"))

  local_mocked_bindings(cpp_uia_get_value = function(ptr) stop("E_ACCESSDENIED"))
  expect_true(value_took(el, "secret"))             # password fields refuse the read

  local_mocked_bindings(cpp_uia_get_value = function(ptr) "a\r\nb")
  expect_true(value_took(el, "a\nb"))
})

test_that("rpa_type(secret = TRUE) uses SetValue only on a UIA password control", {
  fake <- structure(list(ptr = "ptr"), class = "winrpa_element")
  calls <- character()
  is_pw <- 0L
  local_mocked_bindings(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_element_info = function(ptr) list(patterns = c("Value", "Text")),
    cpp_uia_is_password = function(ptr) is_pw,
    cpp_uia_set_value = function(ptr, value) { calls <<- c(calls, "setvalue"); list(unchanged = FALSE) },
    cpp_uia_get_value = function(ptr) stop("E_ACCESSDENIED"),
    cpp_uia_set_focus = function(ptr) { calls <<- c(calls, "focus"); invisible(TRUE) },
    rpa_key_chord = function(keys, ...) { calls <<- c(calls, paste(keys, collapse = "+")); invisible(TRUE) },
    cpp_type_text = function(text, mode, delay) { calls <<- c(calls, paste0("type:", mode)); invisible(TRUE) }
  )
  # A self-masking TextBox (MAUI password Entry): not IsPassword, so keystrokes, never SetValue.
  rpa_type(fake, "Test-1234", secret = TRUE)
  expect_equal(calls, c("focus", "ctrl+a", "type:unicode"))
  # The provider does not answer IsPassword: keystrokes as well.
  calls <- character(); is_pw <- NA_integer_
  rpa_type(fake, "Test-1234", secret = TRUE)
  expect_false("setvalue" %in% calls)
  # A real password control: SetValue, as before.
  calls <- character(); is_pw <- 1L
  rpa_type(fake, "Test-1234", secret = TRUE)
  expect_equal(calls, "setvalue")
  # Not a secret: SetValue first, whatever IsPassword says.
  calls <- character(); is_pw <- 0L
  rpa_type(fake, "cardio1")
  expect_equal(calls[1], "setvalue")
})
