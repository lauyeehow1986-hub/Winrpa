fake_element <- function() structure(list(ptr = NULL), class = "winrpa_element")

test_that("rpa_excel_properties lists Excel's custom properties with valid GUIDs and types", {
  p <- rpa_excel_properties
  expect_s3_class(p, "data.frame")
  expect_equal(nrow(p), 27L)
  expect_false(anyDuplicated(p$name) > 0)
  expect_false(anyDuplicated(toupper(p$guid)) > 0)
  expect_true(all(grepl("^\\{[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}\\}$", toupper(p$guid))))
  expect_true(all(p$type %in% c("string", "int", "bool")))
  expect_true(all(c("CellFormula", "TableFullRowCount", "TableFullRowPosition") %in% p$name))
})

test_that("rpa_uia_property validates its arguments before touching UIA", {
  el <- fake_element()
  expect_error(rpa_uia_property(list(), "{E244641A-2785-41E9-A4A7-5BE5FE531507}"), "winrpa_element")
  expect_error(rpa_uia_property(el, "not-a-guid"), "one GUID")
  expect_error(rpa_uia_property(el, c("{E244641A-2785-41E9-A4A7-5BE5FE531507}", "{E244641A-2785-41E9-A4A7-5BE5FE531507}")), "one GUID")
  expect_error(rpa_uia_property(el, "{E244641A-2785-41E9-A4A7-5BE5FE531507}", type = "double"), "should be one of")
  expect_error(rpa_uia_property(el, "{E244641A-2785-41E9-A4A7-5BE5FE531507}", name = ""), "non-empty")
})

test_that("rpa_uia_property passes a braced upper-case GUID and the type code to the engine", {
  seen <- NULL
  local_mocked_bindings(
    rpa_session_check = function() invisible(TRUE),
    cpp_uia_custom_property = function(ptr, guid, type, name) {
      seen <<- list(guid = guid, type = type, name = name)
      list(supported = TRUE, value = 42L)
    }
  )
  expect_identical(rpa_uia_property(fake_element(), "e244641a-2785-41e9-a4a7-5be5fe531507", "int", "X"), 42L)
  expect_identical(seen, list(guid = "{E244641A-2785-41E9-A4A7-5BE5FE531507}", type = 1L, name = "X"))
})

test_that("rpa_excel_property looks the property up by name", {
  seen <- NULL
  local_mocked_bindings(
    rpa_session_check = function() invisible(TRUE),
    cpp_uia_custom_property = function(ptr, guid, type, name) {
      seen <<- list(guid = guid, type = type, name = name)
      list(supported = TRUE, value = "=SUM(A1:A2)")
    }
  )
  p <- rpa_excel_properties[rpa_excel_properties$name == "CellFormula", ]
  expect_identical(rpa_excel_property(fake_element(), "CellFormula"), "=SUM(A1:A2)")
  expect_identical(seen$guid, toupper(p$guid))
  expect_identical(seen$type, match(p$type, c("string", "int", "bool")) - 1L)
  expect_identical(seen$name, "CellFormula")
  expect_error(rpa_excel_property(fake_element(), "NoSuchProperty"), "Excel's UIA properties")
})
