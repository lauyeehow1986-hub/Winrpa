fake_window <- function() structure(list(ptr = "fake"), class = "winrpa_element")

mock_window <- function(class_name, image, pid = 4242L) {
  list(
    rpa_session_check = function(...) invisible(TRUE),
    cpp_uia_element_info = function(ptr) list(class_name = class_name, pid = pid, name = "w"),
    cpp_process_list = function() list(pid = c(1L, pid), parent_pid = c(0L, 1L), name = c("System", image)),
    cpp_uia_find_elements = function(...) list()
  )
}

test_that("remote_client_name() knows clients by process and by window class", {
  expect_equal(remote_client_name("TscShellContainerClass", "mstsc.exe"),
               "Remote Desktop Connection (mstsc.exe)")
  expect_equal(remote_client_name("RAIL_WINDOW", "msrdc.exe"), "RemoteApp window (msrdc.exe)")
  expect_equal(remote_client_name("Transparent Windows Client", NA), "Citrix Workspace")
  expect_equal(remote_client_name("SomeClass", "WFICA32.EXE"), "Citrix Workspace (wfica32.exe)")
  # Viewers run from their download keep a versioned name.
  expect_equal(remote_client_name("FLTK", "vncviewer64-1.16.2.exe"), "VNC viewer (vncviewer64-1.16.2.exe)")
  expect_equal(remote_client_name("FLTK", "VNCViewer.exe"), "VNC viewer (vncviewer.exe)")
  expect_equal(remote_client_name("x", "tvnviewer-2.8.85.exe"), "TightVNC viewer (tvnviewer-2.8.85.exe)")
  expect_true(is.na(remote_client_name("x", "vncviewerhelper.exe")))
  expect_true(is.na(remote_client_name("Notepad", "notepad.exe")))
  expect_true(is.na(remote_client_name(NA, NA)))
})

test_that("rpa_remote_client() names the client of a window, or gives NA", {
  do.call(local_mocked_bindings, mock_window("TscShellContainerClass", "mstsc.exe"))
  expect_equal(rpa_remote_client(fake_window()), "Remote Desktop Connection (mstsc.exe)")

  do.call(local_mocked_bindings, mock_window("Notepad", "notepad.exe"))
  expect_true(is.na(rpa_remote_client(fake_window())))
})

test_that("rpa_find() under a remote-desktop window stops with a classed error", {
  do.call(local_mocked_bindings, mock_window("TscShellContainerClass", "mstsc.exe"))
  err <- expect_error(rpa_find(fake_window(), name = "User ID"), class = "winrpa_remote_session")
  expect_s3_class(err, "winrpa_not_found")
  expect_match(conditionMessage(err), "remote session: pixels only", fixed = TRUE)
  expect_match(conditionMessage(err), "mstsc.exe", fixed = TRUE)
  expect_equal(err$client, "Remote Desktop Connection (mstsc.exe)")

  # Any other window: the plain "no match" error.
  do.call(local_mocked_bindings, mock_window("Notepad", "notepad.exe"))
  err <- expect_error(rpa_find(fake_window(), name = "User ID"), "No UI element matched")
  expect_false(inherits(err, "winrpa_remote_session"))
})

test_that("rpa_wait_find() under a remote-desktop window stops within 5 s, not at its timeout", {
  do.call(local_mocked_bindings, mock_window("TscShellContainerClass", "mstsc.exe"))
  t0 <- proc.time()[["elapsed"]]
  expect_error(rpa_wait_find(fake_window(), name = "User ID", timeout = 30, interval = 0.05),
               class = "winrpa_remote_session")
  took <- proc.time()[["elapsed"]] - t0
  expect_lt(took, 5)
  expect_gte(took, 0.9)   # the 1 s grace for the client's own chrome

  # A shorter timeout than the grace still ends with the classed error.
  expect_error(rpa_wait_find(fake_window(), name = "User ID", timeout = 0.2, interval = 0.05),
               class = "winrpa_remote_session")

  # A match inside the client (its connection bar, say) is still returned.
  local_mocked_bindings(cpp_uia_find_elements = function(...) list("hit"))
  expect_s3_class(rpa_wait_find(fake_window(), name = "Minimize", timeout = 5), "winrpa_element")
})

test_that("rpa_wait_find() elsewhere still waits out its timeout", {
  do.call(local_mocked_bindings, mock_window("Notepad", "notepad.exe"))
  err <- expect_error(rpa_wait_find(fake_window(), name = "User ID", timeout = 0.3, interval = 0.05),
                      "Timed out")
  expect_false(inherits(err, "winrpa_remote_session"))
})

test_that("cpp_process_list() gives a program started by rpa_launch() its long file name", {
  skip_on_cran()
  skip_if_not(.Platform$OS.type == "windows")
  # R starts a long-named program by its 8.3 path, so Toolhelp lists e.g. vncviewer64-1.16.2.exe
  # as VNCVIE~1.EXE and the remote-client check would miss it.
  dir <- tempfile("winrpa-longname-")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  exe <- file.path(dir, "winrpa-long-name-ping-1.2.3.exe")
  skip_if_not(file.copy(file.path(Sys.getenv("SystemRoot"), "System32", "PING.EXE"), exe))
  before <- cpp_process_list()$pid
  rpa_launch(exe, args = c("-n", "6", "127.0.0.1"), invisible = TRUE)
  found <- character()
  for (i in 1:40) {
    p <- cpp_process_list()
    new <- !(p$pid %in% before) & grepl("ping", p$name, ignore.case = TRUE)
    found <- p$name[new]
    if (length(found)) break
    Sys.sleep(0.05)
  }
  for (pid in p$pid[new]) tools::pskill(pid)
  expect_identical(found, basename(exe))
})
