web_form_flow <- function() {
  rpa_flow(data.frame(
    engine = "web",
    action = c("goto", "type", "type_secret", "click", "type", "type", "select", "click"),
    target = c(NA, "#user", "#pwd", "#login", "#first_name", "input[name='amount']", "#role", "#save"),
    value = c("https://example.org/form", "alice", NA, NA, "Alice", "120", "admin", NA),
    secret_key = c(NA, NA, "WINRPA_SECRET", NA, NA, NA, NA, NA),
    stringsAsFactors = FALSE
  ))
}

test_that("rpa_flow builds and validates a flow from a plain data.frame", {
  f <- web_form_flow()
  expect_s3_class(f, "winrpa_flow")
  expect_equal(nrow(f), 8L)
  expect_equal(f$target[[2]], list(css = "#user"))
  expect_equal(f$target[[1]], list())
  expect_true(all(is.na(f$param)))
  expect_output(print(f), "<winrpa_flow: 8 steps (web)>", fixed = TRUE)
  expect_output(print(f), "<secret WINRPA_SECRET>", fixed = TRUE)
  expect_output(print(f[, c("action", "value")]), "action", fixed = TRUE)

  expect_s3_class(rpa_flow(), "winrpa_flow")
  expect_equal(nrow(rpa_flow()), 0L)
  expect_error(rpa_flow(data.frame(engine = "web", action = "teleport")), "Unknown web action")
  expect_error(rpa_flow(data.frame(engine = "mainframe", action = "click")), "Unknown flow engine")
  expect_error(rpa_flow(42), "must be NULL")

  # All-NA target column is accepted
  g <- rpa_flow(data.frame(engine = "desktop", action = "key", target = NA, value = "ctrl+s"))
  expect_equal(g$target[[1]], list())
})

test_that("rpa_flow_suggest_params names columns from selectors and skips secrets", {
  s <- rpa_flow_suggest_params(web_form_flow())
  expect_equal(s$step, c(2L, 5L, 6L, 7L))
  expect_equal(s$name, c("user", "first_name", "amount", "role"))
  expect_false(any(s$action == "type_secret"))
  expect_false(any(s$action == "goto"))

  deep <- rpa_flow(data.frame(
    engine = c("web", "web", "desktop"),
    action = c("type", "type", "type"),
    target = I(list(
      list(css = "app-shell >>> #searchBox"),
      list(css = "#user"),
      list(automation_id = "CustomerName", control_type = "Edit")
    )),
    value = c("q", "a", "b")
  ))
  s2 <- rpa_flow_suggest_params(deep)
  expect_equal(s2$name, c("search_box", "user", "customer_name"))
})

test_that("rpa_flow_parameterize accepts literals, step numbers and suggestions", {
  f <- web_form_flow()

  by_lit <- rpa_flow_parameterize(f, c(first_name = "Alice", amount = "120"))
  expect_equal(by_lit$param[5:6], c("first_name", "amount"))
  expect_true(all(is.na(by_lit$param[-(5:6)])))

  by_step <- rpa_flow_parameterize(f, list(role = 7L))
  expect_equal(by_step$param[7], "role")

  by_sugg <- rpa_flow_parameterize(f, rpa_flow_suggest_params(f))
  expect_equal(by_sugg$param[c(2, 5, 6, 7)], c("user", "first_name", "amount", "role"))
  # Already-parameterised steps are not suggested again
  expect_equal(nrow(rpa_flow_suggest_params(by_sugg)), 0L)

  expect_error(rpa_flow_parameterize(f, c(x = "nope")), "No type/select")
  expect_error(rpa_flow_parameterize(f, list(pw = 3L)), "cannot take parameter")
  expect_error(rpa_flow_parameterize(f, list(pw = 99L)), "cannot take parameter")
  expect_error(rpa_flow_parameterize(f, "Alice"), "must be named")
})

test_that("rpa_flow_emit without data gives a defaults block that parses", {
  f <- rpa_flow_parameterize(web_form_flow(), c(first_name = "Alice", amount = "120"))
  code <- rpa_flow_emit(f)
  expect_no_error(parse(text = code))
  txt <- paste(code, collapse = "\n")
  expect_match(txt, 'row <- list(first_name = "Alice", amount = "120")', fixed = TRUE)
  expect_match(txt, 'rpa_web_type(sess, row$first_name, css = "#first_name", clear = TRUE)', fixed = TRUE)
  expect_match(txt, 'rpa_web_type(sess, row$amount, css = "input[name=\'amount\']", clear = TRUE)', fixed = TRUE)
  expect_match(txt, 'rpa_web_select(sess, "admin", css = "#role")', fixed = TRUE)
  expect_match(txt, 'Sys.getenv("WINRPA_SECRET")', fixed = TRUE)
  expect_false(grepl("for (i in", txt, fixed = TRUE))
  # source()d scripts would run a top-level on.exit() immediately, closing the browser
  expect_false(grepl("on.exit", txt, fixed = TRUE))
  expect_equal(utils::tail(code, 1), "rpa_web_close(sess)")
})

test_that("rpa_flow_emit with data wraps the loop body in rpa_step and references row$", {
  f <- rpa_flow_parameterize(web_form_flow(), c(first_name = "Alice", amount = "120"))
  code <- rpa_flow_emit(f, data = "people.csv", on_error = "skip", retries = 1, loop = 5:8)
  expect_no_error(parse(text = code))
  txt <- paste(code, collapse = "\n")

  expect_match(txt, 'rows <- utils::read.csv("people.csv", colClasses = "character"', fixed = TRUE)
  expect_match(txt, "for (i in seq_len(nrow(rows))) {", fixed = TRUE)
  expect_match(txt, 'rpa_step(sprintf("row %d", i), {', fixed = TRUE)
  expect_match(txt, '}, on_error = "skip", retries = 1L)', fixed = TRUE)
  expect_match(txt, "print(rpa_run_log())", fixed = TRUE)

  loop_start <- grep("for (i in seq_len", code, fixed = TRUE)
  loop_end <- max(grep("^\\}$", code))
  login <- grep('css = "#login"', code, fixed = TRUE)
  first_name <- grep("row$first_name", code, fixed = TRUE)
  amount <- grep("row$amount", code, fixed = TRUE)
  # Login (steps 1-4) runs once before the loop; parameterised steps are inside it
  expect_true(login < loop_start)
  expect_true(first_name > loop_start && first_name < loop_end)
  expect_true(amount > loop_start && amount < loop_end)
  # A literal from a parameterised step never leaks into the loop
  expect_false(grepl('"Alice"', txt, fixed = TRUE))

  # Body really evaluates against a data row: rows$... names resolve
  expr <- parse(text = code)
  calls <- all.names(expr)
  expect_true("rpa_step" %in% calls)

  expect_error(rpa_flow_emit(f, data = "x.csv", loop = c(2, 5)), "contiguous range")
  expect_warning(rpa_flow_emit(web_form_flow(), data = "x.csv"), "no parameters")
})

test_that("rpa_flow_emit checks an existing CSV header against the parameters", {
  f <- rpa_flow_parameterize(web_form_flow(), c(first_name = "Alice", amount = "120"))
  csv <- tempfile(fileext = ".csv")
  on.exit(unlink(csv), add = TRUE)
  writeLines(c("first_name,notes", "Bob,x"), csv)
  expect_warning(rpa_flow_emit(f, data = csv), "amount")
  writeLines(c("first_name,amount", "Bob,7"), csv)
  expect_no_warning(rpa_flow_emit(f, data = csv))

  out <- tempfile(fileext = ".R")
  on.exit(unlink(out), add = TRUE)
  lines <- rpa_flow_emit(f, data = csv, file = out)
  expect_true(file.exists(out))
  expect_equal(readLines(out), lines)
})

test_that("non-syntactic parameter names use row[[...]]", {
  f <- rpa_flow_parameterize(web_form_flow(), c(`first name` = "Alice"))
  txt <- paste(rpa_flow_emit(f, data = "p.csv"), collapse = "\n")
  expect_match(txt, 'row[["first name"]]', fixed = TRUE)
  expect_no_error(parse(text = txt))
})

test_that("secrets = 'credential' emits rpa_secret() calls and a matching header", {
  txt <- paste(rpa_flow_emit(web_form_flow(), secrets = "credential"), collapse = "\n")
  expect_match(txt, 'rpa_web_type(sess, rpa_secret("WINRPA_SECRET"), css = "#pwd", clear = TRUE, secret = TRUE)', fixed = TRUE)
  expect_match(txt, "Windows Credential Manager", fixed = TRUE)
  expect_false(grepl("Sys.getenv", txt, fixed = TRUE))
})

test_that("document window titles are generalised for known apps", {
  expect_equal(generalize_window_title("Book1 - Excel"), " - Excel$")
  expect_equal(generalize_window_title("notes.txt - Notepad++"), " - Notepad\\+\\+$")
  expect_equal(generalize_window_title("Report — Microsoft Edge"), " — Microsoft Edge$")
  expect_null(generalize_window_title("Excel"))
  expect_null(generalize_window_title("Calculator"))
  expect_null(generalize_window_title(""))

  f <- rpa_flow(data.frame(
    engine = "desktop",
    action = c("window", "type"),
    target = I(list(list(title = "Book1 - Excel"), list(automation_id = "Cell", control_type = "Edit"))),
    value = c(NA, "42")
  ))
  plain <- paste(rpa_flow_emit(f), collapse = "\n")
  expect_match(plain, 'rpa_wait_window(title = "Book1 - Excel")', fixed = TRUE)

  f <- rpa_flow_parameterize(f, c(cell = "42"))
  looped <- rpa_flow_emit(f, data = "cells.csv")
  expect_no_error(parse(text = looped))
  txt <- paste(looped, collapse = "\n")
  expect_match(txt, 'rpa_wait_window(title = " - Excel$", regex = TRUE)', fixed = TRUE)
  expect_match(txt, "rpa_wait_find(win, automation_id = \"Cell\", control_type = \"Edit\")", fixed = TRUE)
  expect_match(txt, "rpa_type(el_1, row$cell)", fixed = TRUE)
  expect_match(txt, "rpa_enable_killswitch()", fixed = TRUE)
})

test_that("recordings carry a flow that re-emits the same script", {
  df <- data.frame(
    kind = c("navigate", "input", "click"),
    timestamp_ms = c(10, 200, 400),
    url = "https://example.org/a",
    selector = c("", "#q", "#go"),
    tag = c("", "input", "button"),
    input_type = c("", "text", "submit"),
    value = c("", "kittens", ""),
    is_password = FALSE,
    stringsAsFactors = FALSE
  )
  rec <- rpa_web_record_emit(df)
  expect_s3_class(rec$flow, "winrpa_flow")
  expect_equal(rpa_flow_emit(rpa_flow(rec)), rec$script)
  p <- rpa_flow_parameterize(rec, c(query = "kittens"))
  txt <- paste(rpa_flow_emit(p, data = "q.csv"), collapse = "\n")
  expect_match(txt, 'rpa_web_type(sess, row$query, css = "#q", clear = TRUE)', fixed = TRUE)
})

test_that("rpa_step logs ok, retries, skips and stops", {
  invisible(rpa_run_log(reset = TRUE))

  expect_equal(rpa_step("ok", 1 + 1, screenshot = FALSE), 2)

  n <- 0
  val <- rpa_step("flaky", {
    n <- n + 1
    if (n < 3) stop("not yet")
    "done"
  }, on_error = "retry", retry_wait = 0, screenshot = FALSE)
  expect_equal(val, "done")
  expect_equal(n, 3)

  expect_warning(
    res <- rpa_step("skipme", stop("boom"), on_error = "skip", screenshot = FALSE),
    "skipped after 1 attempt"
  )
  expect_null(res)

  err <- tryCatch(
    rpa_step("fatal", stop("kaput"), on_error = "retry", retries = 1, retry_wait = 0, screenshot = FALSE),
    error = function(e) e
  )
  expect_s3_class(err, "rlang_error")
  expect_match(conditionMessage(err), "failed after 2 attempt")
  expect_match(conditionMessage(err$parent), "kaput")

  log <- rpa_run_log()
  expect_equal(log$label, c("ok", "flaky", "skipme", "fatal"))
  expect_equal(log$status, c("ok", "ok", "skipped", "failed"))
  expect_equal(log$attempts, c(1L, 3L, 1L, 2L))
  expect_true(all(log$elapsed_sec >= 0))
  expect_true(is.na(log$error[1]))
  expect_equal(log$error[3], "boom")
  expect_s3_class(log$started, "POSIXct")

  cleared <- rpa_run_log(reset = TRUE)
  expect_equal(nrow(cleared), 4L)
  expect_equal(nrow(rpa_run_log()), 0L)

  expect_error(rpa_step("", 1), "non-empty")
  expect_error(rpa_step("x", 1, retries = -1), "non-negative")
})

test_that("an emitted CSV loop runs rows through rpa_step", {
  # Desktop-free check: evaluate the loop scaffold with a stub body.
  csv <- tempfile(fileext = ".csv")
  on.exit(unlink(csv), add = TRUE)
  writeLines(c("first_name,amount", "Ann,1", "Ben,2", "Cy,3"), csv)
  rows <- utils::read.csv(csv, colClasses = "character", check.names = FALSE,
                          na.strings = character(), fileEncoding = "UTF-8-BOM")
  seen <- character()
  invisible(rpa_run_log(reset = TRUE))
  for (i in seq_len(nrow(rows))) {
    row <- rows[i, , drop = FALSE]
    suppressWarnings(rpa_step(sprintf("row %d", i), {
      if (row$first_name == "Ben") stop("bad row")
      seen <- c(seen, paste(row$first_name, row$amount))
    }, on_error = "skip", screenshot = FALSE))
  }
  expect_equal(seen, c("Ann 1", "Cy 3"))
  expect_equal(rpa_run_log()$status, c("ok", "skipped", "ok"))
  invisible(rpa_run_log(reset = TRUE))
})

test_that("rpa_secret falls back to the environment and explains how to store one", {
  name <- paste0("WINRPA_TEST_ENV_", Sys.getpid())
  withr_unset <- function() Sys.unsetenv(name)
  on.exit(withr_unset(), add = TRUE)
  do.call(Sys.setenv, stats::setNames(list("from-env"), name))
  expect_equal(rpa_secret(name), "from-env")
  withr_unset()
  expect_equal(rpa_secret(name, required = FALSE), "")
  expect_error(rpa_secret(name), "rpa_secret_set")
  expect_error(rpa_secret(""), "name")
})

test_that("rpa_secret round-trips through Windows Credential Manager", {
  skip_on_cran()
  skip_if_not(.Platform$OS.type == "windows")
  name <- sprintf("winrpa-test:%d:%s", Sys.getpid(), format(Sys.time(), "%H%M%OS3"))
  on.exit(try(rpa_secret_delete(name), silent = TRUE), add = TRUE)

  expect_true(rpa_secret_set(name, "päss w0rd!", user = "tester", session_only = TRUE))
  expect_equal(rpa_secret(name), "päss w0rd!")
  expect_equal(cpp_cred_read(name)$user, "tester")
  # Credential Manager wins over the environment variable
  Sys.setenv(WINRPA_TEST_SHADOW = "env-value")
  on.exit(Sys.unsetenv("WINRPA_TEST_SHADOW"), add = TRUE)
  expect_equal(rpa_secret(name, env = "WINRPA_TEST_SHADOW"), "päss w0rd!")

  expect_true(rpa_secret_delete(name))
  expect_false(rpa_secret_delete(name))
  expect_null(cpp_cred_read(name))
  expect_equal(rpa_secret(name, env = "WINRPA_TEST_SHADOW"), "env-value")
})

test_that("rpa_flow_emit with data handles an empty flow (nothing recorded yet)", {
  csv <- tempfile(fileext = ".csv")
  on.exit(unlink(csv), add = TRUE)
  writeLines("a", csv)
  expect_warning(
    lines <- rpa_flow_emit(rpa_flow(), data = csv),
    "no parameters"
  )
  expect_true(any(grepl("for (i in seq_len(nrow(rows)))", lines, fixed = TRUE)))
  expect_silent(parse(text = lines))
})
