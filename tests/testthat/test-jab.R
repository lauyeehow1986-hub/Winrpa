# Java Access Bridge client. The pure-R parts run anywhere; loading the bridge needs a 64-bit
# JDK/JRE on the machine but no Java app running. The live Swing test is in stress/ (swing-jab).

test_that("rpa_jab_enabled reads the per-user switch", {
  home <- tempfile("jabhome")
  dir.create(home)
  old <- Sys.getenv("USERPROFILE")
  Sys.setenv(USERPROFILE = home)
  on.exit({ Sys.setenv(USERPROFILE = old); unlink(home, recursive = TRUE) }, add = TRUE)
  expect_false(rpa_jab_enabled())
  writeLines(c("screen_magnifier_present=true"), file.path(home, ".accessibility.properties"))
  expect_false(rpa_jab_enabled())
  writeLines(c("assistive_technologies=com.sun.java.accessibility.AccessBridge"),
             file.path(home, ".accessibility.properties"))
  expect_true(rpa_jab_enabled())
})

test_that("jab_find_dll prefers an explicit path, then WINRPA_JAB_DLL", {
  old <- Sys.getenv("WINRPA_JAB_DLL", NA)
  Sys.setenv(WINRPA_JAB_DLL = "C:/x/WindowsAccessBridge-64.dll")
  on.exit(if (is.na(old)) Sys.unsetenv("WINRPA_JAB_DLL") else Sys.setenv(WINRPA_JAB_DLL = old), add = TRUE)
  expect_identical(jab_find_dll("D:/y.dll"), "D:/y.dll")
  expect_identical(jab_find_dll(), "C:/x/WindowsAccessBridge-64.dll")
})

test_that("JAB functions reject non-Java elements", {
  expect_error(rpa_jab_click(list()), "Java element")
  expect_error(rpa_jab_tree(NULL), "Java element")
  expect_error(rpa_jab_table_cell("x", 0, 0), "Java element")
})

test_that("the bridge loads and refuses a window that is not Java", {
  skip_on_cran()
  skip_if_not(.Platform$OS.type == "windows")
  dll <- jab_find_dll()
  skip_if_not(file.exists(dll), "no 64-bit JDK/JRE with WindowsAccessBridge-64.dll")
  res <- rpa_jab_start(dll)
  expect_true(res$ok)
  expect_true(winrpa:::cpp_jab_started())
  w <- rpa_windows()
  w <- w[!grepl("^SunAwt", w$class_name) & w$hwnd != 0, , drop = FALSE]
  skip_if(nrow(w) == 0, "no top-level window to test with")
  expect_false(winrpa:::cpp_jab_is_java_window(winrpa:::jab_hwnd(w$hwnd[[1]]), 5))
  expect_error(rpa_jab_window(w$hwnd[[1]], timeout = 0.2), "Not a Java window")
})

test_that("a missing bridge DLL gives a clear error", {
  skip_on_cran()
  skip_if_not(.Platform$OS.type == "windows")
  skip_if(winrpa:::cpp_jab_started(), "bridge already started in this session")
  expect_error(rpa_jab_start("C:/nope/WindowsAccessBridge-64.dll"), "Could not load")
})

test_that("jab_hwnd accepts hex strings and numbers", {
  expect_identical(jab_hwnd("0x1012A"), 65834)
  expect_identical(jab_hwnd(65834L), 65834)
  expect_error(jab_hwnd("nope"), "HWND")
  expect_error(jab_hwnd(0), "HWND")
})
