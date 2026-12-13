test_that("value_took trusts SetValue only when the read-back agrees or cannot be read", {
  el <- list(ptr = NULL)
  local_mocked_bindings(cpp_uia_get_value = function(ptr) "cardio1")
  expect_true(value_took(el, "cardio1"))
  expect_false(value_took(el, "cardio2"))

  local_mocked_bindings(cpp_uia_get_value = function(ptr) "")
  expect_false(value_took(el, "cardio1"))           # provider ignored SetValue

  local_mocked_bindings(cpp_uia_get_value = function(ptr) stop("E_ACCESSDENIED"))
  expect_true(value_took(el, "secret"))             # password fields refuse the read

  local_mocked_bindings(cpp_uia_get_value = function(ptr) "a\r\nb")
  expect_true(value_took(el, "a\nb"))
})
