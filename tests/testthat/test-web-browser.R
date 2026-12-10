fake_web_session <- function() {
  structure(
    list(
      ptr = "not-a-real-pointer",
      host = "127.0.0.1",
      port = 19222L,
      pid = 0L,
      browser = "edge",
      headless = TRUE,
      ws_url = "ws://127.0.0.1:19222/devtools/page/ABC123"
    ),
    class = "winrpa_web_session"
  )
}

test_that("web_to_json serialises parsed-JSON shaped R values", {
  expect_identical(web_to_json(NULL), "null")
  expect_identical(web_to_json(TRUE), "true")
  expect_identical(web_to_json(NA), "null")
  expect_identical(web_to_json(5L), "5")
  expect_identical(web_to_json(1767225600), "1767225600")
  expect_identical(web_to_json("a\"b"), "\"a\\\"b\"")
  expect_identical(web_to_json(list()), "[]")
  expect_identical(web_to_json(stats::setNames(list(), character())), "{}")
  expect_identical(
    web_to_json(list(list(name = "sid", secure = TRUE, partitionKey = list(topLevelSite = "https://a.com")))),
    "[{\"name\":\"sid\",\"secure\":true,\"partitionKey\":{\"topLevelSite\":\"https://a.com\"}}]"
  )
  frac <- web_to_json(1767225600.25)
  expect_equal(as.numeric(frac), 1767225600.25)

  # Round-trips through the package's own JSON parser.
  x <- list(cookies = list(list(name = "a", value = "1", expires = 2e9, httpOnly = FALSE)))
  back <- cpp_cdp_parse_json(web_to_json(x))
  expect_identical(back$cookies[[1]]$name, "a")
  expect_equal(back$cookies[[1]]$expires, 2e9)
  expect_false(back$cookies[[1]]$httpOnly)
})

test_that("web_cookie_params keeps settable fields and drops expired cookies", {
  now <- 1.7e9
  ck <- list(
    list(name = "keep", value = "1", domain = ".a.com", path = "/", expires = now + 3600,
         size = 5L, httpOnly = TRUE, secure = TRUE, session = FALSE, sameSite = "Lax",
         priority = "Medium", sourceScheme = "Secure", sourcePort = 443L),
    list(name = "old", value = "2", domain = ".a.com", path = "/", expires = now - 10,
         session = FALSE),
    list(name = "sess", value = "3", domain = "b.org", path = "/", expires = -1,
         session = TRUE),
    list(value = "nameless")
  )
  out <- web_cookie_params(ck, now = now)
  expect_length(out, 2L)
  expect_identical(vapply(out, `[[`, "", "name"), c("keep", "sess"))
  expect_false("size" %in% names(out[[1]]))
  expect_false("session" %in% names(out[[1]]))
  expect_identical(out[[1]]$sameSite, "Lax")
  expect_null(out[[2]]$expires)
})

test_that("web_validate_profile refuses the everyday browser profiles", {
  expect_identical(web_validate_profile(NULL), "")
  expect_error(web_validate_profile(""), "non-empty")
  lad <- Sys.getenv("LOCALAPPDATA", "")
  skip_if(!nzchar(lad), "LOCALAPPDATA not set")
  expect_error(
    web_validate_profile(file.path(lad, "Google", "Chrome", "User Data")),
    "everyday profile"
  )
  expect_error(
    web_validate_profile(file.path(lad, "Microsoft", "Edge", "User Data", "Default")),
    "everyday profile"
  )
  dedicated <- file.path(tempdir(), "winrpa-profile-test")
  on.exit(unlink(dedicated, recursive = TRUE), add = TRUE)
  out <- web_validate_profile(dedicated)
  expect_true(dir.exists(dedicated))
  expect_true(nzchar(out))
})

test_that("download file names are sanitised and made unique", {
  expect_identical(web_safe_filename("report.csv", "guid"), "report.csv")
  expect_identical(web_safe_filename("../../evil.exe", "guid"), "evil.exe")
  expect_identical(web_safe_filename("a:b?c.txt", "guid"), "a_b_c.txt")
  expect_identical(web_safe_filename("", "guid"), "guid")
  expect_identical(web_safe_filename(" . ", "guid"), "guid")

  d <- file.path(tempdir(), "winrpa-dl-test")
  dir.create(d, showWarnings = FALSE)
  on.exit(unlink(d, recursive = TRUE), add = TRUE)
  expect_identical(basename(web_unique_path(d, "r.csv")), "r.csv")
  file.create(file.path(d, "r.csv"))
  expect_identical(basename(web_unique_path(d, "r.csv")), "r (1).csv")
  file.create(file.path(d, "r (1).csv"))
  expect_identical(basename(web_unique_path(d, "r.csv")), "r (2).csv")
  file.create(file.path(d, "noext"))
  expect_identical(basename(web_unique_path(d, "noext")), "noext (1)")

  # A finished "allowAndName" download (<dir>/<guid>) is renamed.
  writeLines("x,y", file.path(d, "GUID-1"))
  row <- list(guid = "GUID-1", file_path = "", suggested_filename = "r.csv")
  final <- web_finalize_download(d, row)
  expect_identical(basename(final), "r (2).csv")
  expect_false(file.exists(file.path(d, "GUID-1")))
  expect_error(web_finalize_download(d, list(guid = "nope", file_path = "", suggested_filename = "z.csv")),
               "not found")
})

test_that("web_target_id extracts the DevTools page id", {
  expect_identical(web_target_id(fake_web_session()), "ABC123")
  expect_identical(web_target_id(list(ws_url = NULL)), "")
})

test_that("Phase B helpers validate their arguments before touching CDP", {
  s <- fake_web_session()
  expect_error(rpa_web_download_dir(s, ""), "non-empty")
  expect_error(rpa_web_wait_download(s, timeout = -1), "non-negative")
  expect_error(rpa_web_wait_download(s, pattern = NA_character_), "non-empty")
  expect_error(rpa_web_dialog_policy(s, "maybe"), "should be one of")
  expect_error(rpa_web_on_dialog(s, accept = NA), "accept")
  expect_error(rpa_web_switch_tab(s, url = ""), "non-empty")
  expect_error(rpa_web_switch_tab(s, index = 0), "positive")
  expect_error(rpa_web_switch_tab(s, activate = NA), "activate")
  expect_error(rpa_web_cookies_load(s, tempfile("missing_cookies_")), "does not exist")
  expect_error(rpa_web_click(s, css = "#a", wait = -1), "non-negative")
  expect_error(rpa_web_click(s, css = "#a", force = NA), "force")
  expect_error(rpa_web_type(s, "x", css = "#a", wait = "soon"), "non-negative")
  expect_error(rpa_pause_for_user(""), "non-empty")
  expect_error(rpa_web_launch(profile = 1), "non-empty")
  expect_error(rpa_web_launch(dialogs = "sometimes"), "should be one of")

  bad <- tempfile("cookies_", fileext = ".json")
  writeLines("[1,2,3]", bad)
  on.exit(unlink(bad), add = TRUE)
  expect_error(rpa_web_cookies_load(s, bad), "not a winrpa cookie file")
})

test_that("actionability probe JS covers each check and mode", {
  loc <- build_locate_js("css", "#go")
  click_js <- build_actionability_js(loc, "click")
  type_js <- build_actionability_js(loc, "type")
  exists_js <- build_actionability_js(loc, "exists")
  expect_match(click_js, "elementFromPoint", fixed = TRUE)
  expect_match(click_js, "aria-disabled", fixed = TRUE)
  expect_match(type_js, "readOnly", fixed = TRUE)
  expect_false(grepl("elementFromPoint", type_js, fixed = TRUE))
  expect_false(grepl("R('hidden')", exists_js, fixed = TRUE))
  expect_match(web_actionability_message("covered:div#overlay"), "covered by another element \\(div#overlay\\)")
  expect_identical(web_actionability_message("disabled"), "is disabled")
})
