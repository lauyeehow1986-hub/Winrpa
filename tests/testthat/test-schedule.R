schedule_script <- function() {
  dir <- tempfile("winrpa_sched_")
  dir.create(dir)
  path <- file.path(dir, "my job.R")
  writeLines("cat('hi\\n')", path)
  path
}

test_that("rpa_schedule dry run builds a daily task definition", {
  script <- schedule_script()
  on.exit(unlink(dirname(script), recursive = TRUE), add = TRUE)
  plan <- rpa_schedule(script, at = "08:30", repeat_mode = "daily", every = 2L,
                       rscript = "C:/R/bin/Rscript.exe", dry_run = TRUE)
  expect_false(plan$registered)
  expect_identical(plan$task, "\\winrpa\\my job")
  xml <- paste(plan$xml, collapse = "\n")
  expect_match(xml, "<ScheduleByDay>", fixed = TRUE)
  expect_match(xml, "<DaysInterval>2</DaysInterval>", fixed = TRUE)
  expect_match(xml, "T08:30:00</StartBoundary>", fixed = TRUE)
  expect_match(xml, "<LogonType>InteractiveToken</LogonType>", fixed = TRUE)
  expect_match(xml, "<MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>", fixed = TRUE)
  expect_match(xml, "<ExecutionTimeLimit>PT120M</ExecutionTimeLimit>", fixed = TRUE)
  # Output goes to a log next to the script through cmd redirection.
  expect_match(xml, "<Command>cmd.exe</Command>", fixed = TRUE)
  expect_match(xml, "my job.log&quot; 2&gt;&amp;1", fixed = TRUE)
  expect_match(xml, "C:\\R\\bin\\Rscript.exe", fixed = TRUE)
  expect_identical(plan$command[1:4], c("schtasks", "/Create", "/TN", "\\winrpa\\my job"))
  expect_false("/F" %in% plan$command)
})

test_that("rpa_schedule builds each trigger type", {
  script <- schedule_script()
  on.exit(unlink(dirname(script), recursive = TRUE), add = TRUE)
  xml_for <- function(...) {
    paste(rpa_schedule(script, "job", rscript = "Rscript.exe", dry_run = TRUE, ...)$xml, collapse = "\n")
  }
  when <- as.POSIXct("2099-01-02 03:04:00")
  once <- xml_for(at = when)
  expect_match(once, "<TimeTrigger>", fixed = TRUE)
  expect_match(once, "<StartBoundary>2099-01-02T03:04:00</StartBoundary>", fixed = TRUE)
  expect_false(grepl("<Repetition>", once, fixed = TRUE))

  expect_match(xml_for(at = when, repeat_mode = "minutes", every = 15), "<Interval>PT15M</Interval>", fixed = TRUE)
  expect_match(xml_for(at = when, repeat_mode = "hourly", every = 3), "<Interval>PT3H</Interval>", fixed = TRUE)

  weekly <- xml_for(at = when, repeat_mode = "weekly", days = c("Mon", "thursday"))
  expect_match(weekly, "<Monday />", fixed = TRUE)
  expect_match(weekly, "<Thursday />", fixed = TRUE)
  expect_false(grepl("<Friday />", weekly, fixed = TRUE))

  monthly <- xml_for(at = when, repeat_mode = "monthly", days = c(1, 15))
  expect_match(monthly, "<Day>1</Day>", fixed = TRUE)
  expect_match(monthly, "<Day>15</Day>", fixed = TRUE)
  expect_match(monthly, "<December />", fixed = TRUE)

  logon <- xml_for(repeat_mode = "logon")
  expect_match(logon, "<LogonTrigger>", fixed = TRUE)
  expect_false(grepl("<StartBoundary>", logon, fixed = TRUE))

  nolog <- xml_for(at = when, log = NULL)
  expect_match(nolog, "<Command>Rscript.exe</Command>", fixed = TRUE)
  expect_false(grepl("cmd.exe", nolog, fixed = TRUE))

  expect_true("/F" %in% rpa_schedule(script, "job", at = when, rscript = "x", overwrite = TRUE, dry_run = TRUE)$command)
})

test_that("rpa_schedule escapes XML and defaults the task name", {
  dir <- tempfile("winrpa_sched_")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  script <- file.path(dir, "a&b (v2).R")
  writeLines("1", script)
  plan <- rpa_schedule(script, at = as.POSIXct("2099-01-01 00:00"), rscript = "x", dry_run = TRUE)
  expect_identical(plan$task, "\\winrpa\\a_b _v2_")
  expect_match(paste(plan$xml, collapse = "\n"), "a&amp;b (v2).R", fixed = TRUE)
})

test_that("rpa_schedule validates its arguments", {
  script <- schedule_script()
  on.exit(unlink(dirname(script), recursive = TRUE), add = TRUE)
  past <- as.POSIXct("2001-01-01 00:00")
  expect_error(rpa_schedule("no/such/file.R", "x", dry_run = TRUE), "existing .R file")
  expect_error(rpa_schedule(script, "bad/name", dry_run = TRUE), "may use letters")
  expect_error(rpa_schedule(script, "", dry_run = TRUE), "non-empty task name")
  expect_error(rpa_schedule(script, "x", at = "25:00", dry_run = TRUE), "HH:MM")
  expect_error(rpa_schedule(script, "x", at = past, dry_run = TRUE), "in the past")
  expect_error(rpa_schedule(script, "x", at = "08:00", repeat_mode = "daily", every = 0, dry_run = TRUE), "positive whole")
  expect_error(rpa_schedule(script, "x", at = "08:00", repeat_mode = "weekly", days = "funday", dry_run = TRUE),
               "Unknown weekday")
  expect_error(rpa_schedule(script, "x", at = "08:00", repeat_mode = "monthly", days = 32, dry_run = TRUE),
               "day numbers 1-31")
  expect_error(rpa_schedule(script, "x", at = "08:00", repeat_mode = "fortnightly", dry_run = TRUE))
  expect_error(rpa_schedule(script, "x", at = "08:00", time_limit = 0, dry_run = TRUE), "positive number of hours")
  # A recurring schedule may start in the past.
  expect_silent(rpa_schedule(script, "x", at = past, repeat_mode = "daily", rscript = "x", dry_run = TRUE))
  # A one-off "HH:MM" that has already passed today rolls to tomorrow.
  plan <- rpa_schedule(script, "x", at = format(Sys.time() - 120, "%H:%M"), rscript = "x", dry_run = TRUE)
  start <- sub(".*<StartBoundary>(.*)</StartBoundary>.*", "\\1", paste(plan$xml, collapse = ""))
  expect_gt(as.POSIXct(start, format = "%Y-%m-%dT%H:%M:%S"), Sys.time())
})

test_that("schtasks arguments are quoted for the Windows command line", {
  expect_identical(schedule_quote_arg("/TN"), "/TN")
  # A bare folder path must not be quoted: "\\winrpa\\" would escape the quote.
  expect_identical(schedule_quote_arg("\\winrpa\\"), "\\winrpa\\")
  expect_identical(schedule_quote_arg("\\winrpa\\my job"), "\"\\winrpa\\my job\"")
  expect_identical(schedule_quote_arg("C:\\a b\\"), "\"C:\\a b\\\\\"")
  expect_identical(schedule_quote_arg("say \"hi\""), "\"say \\\"hi\\\"\"")
})

test_that("rpa_schedule_remove dry run and rpa_schedule_list shape", {
  expect_identical(rpa_schedule_remove("job", dry_run = TRUE),
                   c("schtasks", "/Delete", "/TN", "\\winrpa\\job", "/F"))
  expect_error(rpa_schedule_remove("a\\b", dry_run = TRUE), "may use letters")
  skip_on_cran()
  skip_if_not(.Platform$OS.type == "windows")
  lst <- rpa_schedule_list()
  expect_s3_class(lst, "data.frame")
  expect_named(lst, c("task", "next_run", "status", "last_run", "last_result", "command"))
})
