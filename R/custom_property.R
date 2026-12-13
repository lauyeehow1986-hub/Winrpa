#' Read a Custom UIA Property
#'
#' Some apps publish extra UIA properties of their own, identified by a GUID.
#' Excel (Microsoft 365 version 2102 and later) is the main example: a cell
#' exposes its formula as `CellFormula`, and a table its full row count as
#' `TableFullRowCount`, even for rows that are not on screen. These properties
#' are not in the UIA tree that `rpa_inspect_tree()` shows; a client reads them
#' by registering the same GUID, which gives the property id the app's process
#' uses.
#'
#' `rpa_uia_property()` reads any custom property by GUID.
#' `rpa_excel_property()` reads one of Excel's by name; [rpa_excel_properties]
#' lists them, with their GUIDs and types as Microsoft documents them.
#'
#' @param target A `winrpa_element`.
#' @param guid The property's GUID, as `"{XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX}"`.
#' @param type The property's type: `"string"`, `"int"` or `"bool"`.
#' @param name A programmatic name to register the property under. For a GUID
#'   the app has already registered, the app's name is kept.
#'
#' @return The value: a string, an integer or a logical. `NULL` when the
#'   element does not support the property.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' xl <- rpa_window("- Excel$", regex = TRUE)
#' cell <- rpa_find(xl, name = "A1", control_type = "DataItem")
#' rpa_excel_property(cell, "CellFormula")
rpa_uia_property <- function(target, guid, type = c("string", "int", "bool"), name = guid) {
  assert_element(target)
  type <- match.arg(type)
  if (!is.character(guid) || length(guid) != 1L || is.na(guid) ||
      !grepl("^\\{?[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}\\}?$", guid)) {
    rlang::abort("'guid' must be one GUID, such as \"{E244641A-2785-41E9-A4A7-5BE5FE531507}\".")
  }
  if (!startsWith(guid, "{")) guid <- paste0("{", guid, "}")
  if (!is.character(name) || length(name) != 1L || is.na(name) || !nzchar(name)) {
    rlang::abort("'name' must be a single non-empty string.")
  }
  rpa_session_check()
  res <- cpp_uia_custom_property(target$ptr, toupper(guid), match(type, c("string", "int", "bool")) - 1L, name)
  res$value
}

#' @rdname rpa_uia_property
#' @param property The name of one of Excel's properties, such as
#'   `"CellFormula"` or `"TableFullRowCount"`: see [rpa_excel_properties].
#' @export
rpa_excel_property <- function(target, property) {
  p <- rpa_excel_properties
  if (!is.character(property) || length(property) != 1L || !property %in% p$name) {
    rlang::abort(c("'property' must be one of Excel's UIA properties.",
                   i = paste("For example:", paste(utils::head(p$name, 6), collapse = ", "))))
  }
  i <- match(property, p$name)
  rpa_uia_property(target, p$guid[i], p$type[i], name = property)
}

#' Excel's Custom UIA Properties
#'
#' The custom UIA properties Excel publishes, from Microsoft's "Excel UI
#' Automation custom properties" page (Microsoft 365 version 2102 and later;
#' some need a later build, given in `since`).
#'
#' @format A data frame with columns `name`, `guid`, `type` (`"string"`,
#'   `"int"` or `"bool"`) and `since` (the first Microsoft 365 version that
#'   has it, `NA` when the page gives none beyond 2102).
#' @source <https://learn.microsoft.com/en-us/office/uia/excel/excelcustomproperties>
#' @export
rpa_excel_properties <- data.frame(
  name = c("AreGridlinesVisible", "CellFormula", "CellNumberFormat", "CommentReplyCount",
           "DataValidationPrompt", "HasConditionalFormatting", "HasDataValidation",
           "HasDataValidationDropdown", "TableFullRowCount", "TableFullColumnCount",
           "TableFullRowPosition", "TableFullColumnPosition", "InFilteredRange", "HasFilterDropdown",
           "IsStaleFormula", "CellPythonFormula", "DisplayValueForCenterAcrossSelection",
           "ConditionalFormattingIcon", "HasPhoneticText", "AdjacentToHiddenCells", "DataBarPercent",
           "DynamicArraySpilledColumns", "DynamicArraySpilledRows", "LinkedEntityDomain",
           "RichValueType", "SpilledFromAnchor", "IsDecorative"),
  guid = c("{4BB56516-F354-44CF-A5AA-96B52E968CFD}", "{E244641A-2785-41E9-A4A7-5BE5FE531507}",
           "{626CF4A0-A5AE-448B-A157-5EA4D1D057D7}", "{312F7536-259A-47C7-B192-AA16352522C4}",
           "{7AAEE221-E14D-4DA4-83FE-842AAF06A9B7}", "{DFEF6BBD-7A50-41BD-971F-B5D741569A2B}",
           "{29F2E049-5DE9-4444-8338-6784C5D18ADF}", "{1B93A5CD-0956-46ED-9BBF-016C1B9FD75F}",
           "{D0DC7570-FE91-4FA6-A92B-66AB49211EDF}", "{3A20668F-D66E-4FCF-878D-FBC3B54B35F3}",
           "{0E4B8FA7-2C81-4DF8-A390-935633EE10E5}", "{81FB2803-ECA3-470A-B636-F2DCC46B9361}",
           "{D3A4F745-5A35-4077-ADA1-BE8B49B3A7F7}", "{0097284B-3573-4AAB-8E22-6092B87F8FDD}",
           "{755C0B45-6309-41F7-B368-3B57A45ED5B5}", "{C9C816CA-ACC7-4E34-9C14-AEC0B60F0FB0}",
           "{27425C3C-E7D6-4155-BE0F-75A78AEE06BE}", "{EC06F0BE-30D6-48F8-B6F7-791C610C6C04}",
           "{C599FE13-FC14-4841-94B8-355E1DED76FB}", "{21EFC037-12A0-4CE8-923B-2FBBE49AD6C6}",
           "{873F7BA3-D54C-4762-902A-087EFC0021F0}", "{AABF03B2-7380-4B35-90E3-908261D839F3}",
           "{08365E28-0D3E-4A36-8522-B661C841BE83}", "{E19BC2BA-FABD-4B2F-8AD8-7213B6D28103}",
           "{FA140C41-4CE3-48BD-B82D-D973C2EAA095}", "{D02E2EF6-2D91-420A-BBFC-6C34295883ED}",
           "{532CAFF4-5D7F-4D3E-B3AB-488927E72E4D}"),
  type = c("bool", "string", "string", "int", "string", "bool", "bool", "bool", "int", "int", "int", "int",
           "bool", "bool", "bool", "bool", "string", "string", "bool", "bool", "int", "int", "int",
           "string", "string", "string", "bool"),
  since = c(rep(NA, 12), "2302", "2302", "2307", "2307", "2309", "2404", "2404", rep("2405", 7), "2604"),
  stringsAsFactors = FALSE
)
