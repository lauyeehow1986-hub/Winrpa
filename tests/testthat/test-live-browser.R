# Live browser tests against local fixture pages (no network). They need
# Windows and Edge or Chrome, and are skipped on CRAN. Set
# WINRPA_SKIP_BROWSER=true to skip them elsewhere.

fixture_url <- function(page = "login.html") {
  path <- normalizePath(test_path("fixtures", "site", page), winslash = "/", mustWork = TRUE)
  paste0("file:///", path)
}

live_browser <- function(...) {
  skip_on_cran()
  skip_if_not(.Platform$OS.type == "windows", "needs Windows")
  skip_if(identical(tolower(Sys.getenv("WINRPA_SKIP_BROWSER")), "true"), "WINRPA_SKIP_BROWSER is set")
  # A cold headless browser on a CI runner once never reported its first page load within 15 s
  # (the same commit passed in a parallel run). The first load is set-up, not what these tests
  # check, so it gets one more try in a fresh browser; a second failure fails the test.
  for (attempt in 1:2) {
    sess <- tryCatch(rpa_web_launch(headless = TRUE, ...), error = function(e) e)
    if (inherits(sess, "error")) {
      skip(paste("no browser could be launched:", conditionMessage(sess)))
    }
    loaded <- tryCatch({ rpa_web_goto(sess, fixture_url()); TRUE }, error = function(e) {
      try(rpa_web_close(sess), silent = TRUE)
      if (attempt == 2L) stop(e)
      FALSE
    })
    if (loaded) return(sess)
  }
}

query_of <- function(sess) rpa_web_eval(sess, "location.search")

test_that("live: typing, a deep-selector select and Enter submit the form", {
  sess <- live_browser()
  on.exit(try(rpa_web_close(sess), silent = TRUE), add = TRUE)
  rpa_web_type(sess, "alice", css = "#user")
  rpa_web_type(sess, "pw-not-real", css = "#pwd")
  rpa_web_select(sess, "admin", css = "#role")
  rpa_web_select(sess, "b", css = "#host >>> #inner")
  expect_identical(rpa_web_eval(sess, "document.querySelector('#host').shadowRoot.querySelector('#inner').value"), "b")
  rpa_web_press(sess, "Enter", css = "#pwd", wait_navigation = TRUE)
  q <- query_of(sess)
  expect_match(q, "user=alice", fixed = TRUE)
  expect_match(q, "role=admin", fixed = TRUE)
  expect_identical(rpa_web_text(sess, css = "h1"), "Done")
})

test_that("live: a recorded link click replays as one click, not click plus goto", {
  sess <- live_browser()
  on.exit(try(rpa_web_close(sess), silent = TRUE), add = TRUE)
  rpa_web_record_start(sess)
  rpa_web_click(sess, css = "#next", wait_navigation = TRUE)
  expect_match(query_of(sess), "via=link", fixed = TRUE)
  Sys.sleep(0.5)
  rec <- rpa_web_record_stop(sess)
  script <- paste(rec$script, collapse = "\n")
  expect_match(script, "rpa_web_click(", fixed = TRUE)
  expect_match(script, "#next", fixed = TRUE)
  expect_false(grepl("done.html?via=link", script, fixed = TRUE))
})

test_that("live: a download lands in the download folder", {
  dl <- tempfile("winrpa_dl_")
  dir.create(dl)
  on.exit(unlink(dl, recursive = TRUE), add = TRUE)
  sess <- live_browser(downloads = dl)
  on.exit(try(rpa_web_close(sess), silent = TRUE), add = TRUE)
  rpa_web_click(sess, css = "#dl")
  path <- rpa_web_wait_download(sess, timeout = 30)
  expect_true(file.exists(path))
  expect_identical(basename(path), "report.csv")
  expect_identical(readLines(path), c("a,b", "1,2"))
  expect_gte(nrow(rpa_web_downloads(sess)), 1L)
})

test_that("live: confirm dialogs follow the dialog policy", {
  sess <- live_browser(dialogs = "accept")
  on.exit(try(rpa_web_close(sess), silent = TRUE), add = TRUE)
  rpa_web_click(sess, css = "#ask")
  expect_true(rpa_wait_for(function() identical(rpa_web_text(sess, css = "#out"), "yes"), timeout = 5))
  rpa_web_dialog_policy(sess, "dismiss")
  rpa_web_click(sess, css = "#ask")
  expect_true(rpa_wait_for(function() identical(rpa_web_text(sess, css = "#out"), "no"), timeout = 5))
  log <- rpa_web_dialogs(sess)
  expect_gte(nrow(log), 2L)
  expect_true(all(log$type == "confirm"))
  expect_true(all(log$message == "Proceed?"))
})

test_that("live: a target=_blank link opens a tab we can switch to", {
  sess <- live_browser()
  on.exit(try(rpa_web_close(sess), silent = TRUE), add = TRUE)
  rpa_web_click(sess, css = "#popup")
  tab <- rpa_web_switch_tab(sess, url = "via=popup", timeout = 10)
  rpa_web_wait_load(tab)
  expect_match(query_of(tab), "via=popup", fixed = TRUE)
  expect_gte(nrow(rpa_web_tabs(sess)), 2L)
  rpa_web_close_tab(tab)
})

test_that("live: switching to a tab waits for a slow page to replace the empty one", {
  port_file <- tempfile("winrpa_slow_")
  on.exit(unlink(port_file), add = TRUE)
  sess <- live_browser()
  on.exit(try(rpa_web_close(sess), silent = TRUE), add = TRUE)
  system2("powershell.exe",
          c("-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
            shQuote(normalizePath(test_path("fixtures", "slow_page.ps1"))), "-Out", shQuote(port_file)),
          wait = FALSE, stdout = FALSE, stderr = FALSE)
  rpa_wait_for(function() file.exists(port_file) && file.size(port_file) > 0, timeout = 20)
  port <- scan(port_file, what = 0L, quiet = TRUE)
  rpa_web_eval(sess, sprintf(
    "document.querySelector('#popup').href = 'http://127.0.0.1:%d/?via=slow'; 1", port))
  rpa_web_click(sess, css = "#popup")
  tab <- rpa_web_switch_tab(sess, url = "via=slow", timeout = 15)
  expect_match(query_of(tab), "via=slow", fixed = TRUE)
  rpa_web_wait_load(tab)
  expect_identical(rpa_web_text(tab, css = "h1"), "Slow page")
  rpa_web_close_tab(tab)
})

test_that("live: a recorded download uses the button text and waits for the file", {
  dl <- tempfile("winrpa_dl_")
  dir.create(dl)
  on.exit(unlink(dl, recursive = TRUE), add = TRUE)
  sess <- live_browser(downloads = dl)
  on.exit(try(rpa_web_close(sess), silent = TRUE), add = TRUE)
  rpa_web_record_start(sess)
  rpa_web_click(sess, css = "#react-aria5512345-_r_9_")
  rpa_web_wait_download(sess, timeout = 30)
  rec <- rpa_web_record_stop(sess)
  script <- paste(rec$script, collapse = "\n")
  expect_false(grepl("react-aria", script, fixed = TRUE))
  expect_match(script, "xpath = \"//button[starts-with(normalize-space(.), \\\"Get file\\\")]\"", fixed = TRUE)
  expect_match(script, "rpa_web_download_dir(sess, \"downloads\")", fixed = TRUE)
  expect_match(script, "rpa_web_wait_download(sess", fixed = TRUE)
  expect_match(script, "# Recorded download: report.csv", fixed = TRUE)
  expect_silent(parse(text = rec$script))
})

test_that("live: network idle does not wait for a request that never finishes", {
  sess <- live_browser()
  on.exit(try(rpa_web_close(sess), silent = TRUE), add = TRUE)
  # A listening socket that never accepts: the browser connects and then waits.
  port <- NA_integer_
  srv <- NULL
  for (p in sample(20000:40000, 10)) {
    srv <- tryCatch(serverSocket(p), error = function(e) NULL)
    if (!is.null(srv)) {
      port <- p
      break
    }
  }
  skip_if(is.null(srv), "no free local port")
  on.exit(close(srv), add = TRUE)
  rpa_web_eval(sess, sprintf("fetch('http://127.0.0.1:%d/hang').catch(function(){}); 1", port))
  Sys.sleep(0.3)
  expect_gte(cpp_cdp_event_state(sess$ptr)$in_flight, 1L)
  expect_error(rpa_web_wait_network_idle(sess, stall_ms = Inf, timeout = 2), "in_flight")
  started <- Sys.time()
  rpa_web_wait_network_idle(sess, stall_ms = 1000, timeout = 10)
  expect_lt(as.numeric(difftime(Sys.time(), started, units = "secs")), 5)
})

test_that("live: recording ignores fields filled before it started and random-suffix ids", {
  sess <- live_browser()
  on.exit(try(rpa_web_close(sess), silent = TRUE), add = TRUE)
  rpa_web_type(sess, "alice", css = "#user")
  rpa_web_record_start(sess)
  rpa_web_click(sess, css = "#btn-k3x9qa")
  expect_true(rpa_wait_for(function() identical(rpa_web_text(sess, css = "#out"), "more"), timeout = 5))
  rec <- rpa_web_record_stop(sess)
  script <- paste(rec$script, collapse = "\n")
  expect_false(grepl("alice", script, fixed = TRUE))
  expect_false(grepl("btn-k3x9qa", script, fixed = TRUE))
  expect_match(script, "//button[normalize-space(.)=\\\"Show more\\\"]", fixed = TRUE)
})

test_that("live: closing ends the browser and a saved profile keeps its cookies", {
  sess <- live_browser()
  prof <- sess$profile_dir
  # The session names the process that really owns the debugging port.
  skip_if_not(nzchar(Sys.which("tasklist")), "needs tasklist")
  running <- function(pid) {
    out <- suppressWarnings(system2("tasklist", c("/FI", shQuote(paste("PID eq", pid)), "/NH"), stdout = TRUE))
    any(grepl(sprintf("\\b%d\\b", pid), out))
  }
  expect_true(running(sess$pid))
  rpa_web_close(sess)
  expect_false(running(sess$pid))
  expect_false(dir.exists(prof))

  keep <- tempfile("winrpa_profile_")
  on.exit(unlink(keep, recursive = TRUE), add = TRUE)
  first <- live_browser(profile = keep)
  cdp_call(first, "Network.setCookie", sprintf(
    '{"url":"http://winrpa.test/","name":"login","value":"kept","expires":%.0f}',
    as.numeric(Sys.time()) + 86400
  ))
  rpa_web_close(first)
  expect_true(dir.exists(keep))
  second <- live_browser(profile = keep)
  on.exit(try(rpa_web_close(second), silent = TRUE), add = TRUE, after = FALSE)
  cookies <- cpp_cdp_send(second$ptr, "Network.getAllCookies", "{}", 5000L)
  expect_match(cookies, "kept", fixed = TRUE)
})
