test_that("the ListView functions check their arguments", {
  expect_error(rpa_listview_read("0x1", rows = 0), "row numbers, from 1")
  expect_error(rpa_listview_read("0x1", rows = 1.5), "row numbers, from 1")
  expect_error(rpa_listview_select("0x1", c(1, 2)), "single row number")
  expect_error(rpa_listview_select("0x1", 1, expect = NA), "expect")
  expect_error(rpa_listview_find("0x1", ""), "non-empty string")
  expect_error(rpa_listview_find("0x1", "a", partial = NA), "partial")
  expect_error(rpa_listview_rect("0x1", 1, scroll = NA), "scroll")
})

# Starts the fixture window (Windows PowerShell and WinForms, both part of Windows). It stays
# hidden: the messages do not need it on show.
listview_window <- function() {
  skip_on_cran()
  skip_if_not(.Platform$OS.type == "windows", "needs Windows")
  skip_if_not(rpa_is_interactive_desktop(), "needs a desktop")
  ps <- Sys.which("powershell")
  skip_if_not(nzchar(ps), "needs Windows PowerShell")
  out <- tempfile("listview_", fileext = ".txt")
  script <- normalizePath(test_path("fixtures", "listview.ps1"))
  system2(ps, c("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", shQuote(script),
                "-Out", shQuote(normalizePath(out, mustWork = FALSE))),
          wait = FALSE, stdout = FALSE, stderr = FALSE)
  ready <- function() file.exists(out) && file.size(out) > 0
  until <- Sys.time() + 20
  while (!ready() && Sys.time() < until) Sys.sleep(0.1)
  skip_if_not(ready(), "the test window did not open")
  x <- strsplit(readLines(out, warn = FALSE), " ", fixed = TRUE)[[1]]
  unlink(out)
  list(pid = as.integer(x[1]), plain = x[2], virtual = x[3], form = x[4])
}

test_that("live: an ordinary ListView is read, searched and selected", {
  w <- listview_window()
  on.exit(tools::pskill(w$pid), add = TRUE)
  i <- rpa_listview_info(w$plain)
  expect_identical(i$rows, 3L)
  expect_identical(i$columns, c("Number", "Name"))
  expect_identical(i$view, "report")
  expect_false(i$owner_data)
  expect_identical(i$pid, w$pid)
  expect_identical(i$selected, NA_integer_)

  d <- rpa_listview_read(w$plain)
  expect_identical(d$Number, c("CP-1", "CP-2", "CP-10"))
  expect_identical(d$Name, c("Zoë Tan", "", "Ravi Kumar"))
  expect_identical(rpa_listview_read(w$plain, rows = c(3, 1), columns = "Name")$Name,
                   c("Ravi Kumar", "Zoë Tan"))
  # An empty cell is an empty cell; a list with no text at all is worth a warning.
  expect_warning(rpa_listview_read(w$plain, rows = 2, columns = 2), class = "winrpa_listview_blank")
  expect_error(rpa_listview_read(w$plain, rows = 4), "the list has 3 rows")
  expect_error(rpa_listview_read(w$plain, columns = "Nmae"), "Nmae")

  expect_identical(rpa_listview_find(w$plain, "CP-1"), 1L)
  expect_identical(rpa_listview_find(w$plain, "CP-1", start = 2), NA_integer_)
  expect_identical(rpa_listview_find(w$plain, "CP-1", start = 2, partial = TRUE), 3L)
  expect_identical(rpa_listview_find(w$plain, "cp-10"), NA_integer_)
  expect_identical(rpa_listview_find(w$plain, "Ravi Kumar", column = "Name"), 3L)

  rpa_listview_select(w$plain, 3, expect = "CP-10")
  expect_identical(rpa_listview_info(w$plain)$selected, 3L)
  expect_error(rpa_listview_select(w$plain, 1, expect = "CP-10"), class = "winrpa_stale_element")
  expect_identical(rpa_listview_info(w$plain)$selected, 3L)
  expect_identical(rpa_listview_info(w$plain)$selected_count, 1L)
})

test_that("live: an owner-data ListView is read past what is on show", {
  w <- listview_window()
  on.exit(tools::pskill(w$pid), add = TRUE)
  i <- rpa_listview_info(w$virtual)
  expect_true(i$owner_data)
  expect_identical(i$rows, 5000L)
  d <- rpa_listview_read(w$virtual, rows = c(1, 2500, 5000))
  expect_identical(d$Number, c("V-1", "V-2500", "V-5000"))
  expect_identical(d$Name[3], "name 5000")
  # The app does not answer LVM_FINDITEM here, so the rows are scanned.
  expect_identical(rpa_listview_find(w$virtual, "V-4321"), 4321L)
  expect_error(rpa_listview_rect(w$virtual, 4321, scroll = FALSE), "not on show")
  rpa_listview_select(w$virtual, 4321, expect = "V-4321")
  i <- rpa_listview_info(w$virtual)
  expect_identical(i$selected, 4321L)
  expect_true(i$top <= 4321L && 4321L < i$top + i$per_page + 1L)
  row <- rpa_listview_rect(w$virtual, 4321)
  cell <- rpa_listview_rect(w$virtual, 4321, "Name")
  expect_gt(cell[["left"]], row[["left"]])
  expect_identical(cell[["top"]], row[["top"]])
  expect_gt(row[["bottom"]] - row[["top"]], 8)
})

test_that("live: only a ListView is accepted", {
  w <- listview_window()
  on.exit(tools::pskill(w$pid), add = TRUE)
  expect_error(rpa_listview_info(w$form), "not a Win32 ListView")
})
