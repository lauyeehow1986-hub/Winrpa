# Run a generated script on a schedule with the Windows Task Scheduler.
# Tasks are registered from XML (locale-independent dates, no 261-character
# command limit) under the Task Scheduler folder \winrpa\.

schedule_folder <- "\\winrpa\\"

schedule_task_path <- function(name) {
  if (!is.character(name) || length(name) != 1L || is.na(name) || !nzchar(name)) {
    rlang::abort("'name' must be a single non-empty task name.")
  }
  if (!grepl("^[A-Za-z0-9][A-Za-z0-9 ._-]{0,99}$", name)) {
    rlang::abort("'name' may use letters, digits, spaces, '.', '_' and '-' (at most 100 characters).")
  }
  paste0(schedule_folder, name)
}

xml_escape <- function(x) {
  x <- gsub("&", "&amp;", x, fixed = TRUE)
  x <- gsub("<", "&lt;", x, fixed = TRUE)
  x <- gsub(">", "&gt;", x, fixed = TRUE)
  x <- gsub("\"", "&quot;", x, fixed = TRUE)
  x
}

win_path <- function(path) gsub("/", "\\", path, fixed = TRUE)

schedule_start <- function(at, repeat_mode) {
  if (inherits(at, "POSIXt")) {
    start <- as.POSIXct(at)
  } else if (is.character(at) && length(at) == 1L && !is.na(at) &&
             grepl("^([01]?[0-9]|2[0-3]):[0-5][0-9]$", at)) {
    start <- as.POSIXct(paste(format(Sys.Date()), at), format = "%Y-%m-%d %H:%M")
    if (identical(repeat_mode, "once") && start <= Sys.time()) {
      start <- start + 86400
    }
  } else {
    rlang::abort("'at' must be a date-time (POSIXct) or a \"HH:MM\" time of day.")
  }
  if (is.na(start)) {
    rlang::abort("'at' could not be read as a date-time.")
  }
  if (identical(repeat_mode, "once") && start <= Sys.time()) {
    rlang::abort("'at' is in the past; a one-off task would never run.")
  }
  format(start, "%Y-%m-%dT%H:%M:%S")
}

schedule_trigger_xml <- function(repeat_mode, start, every, days, user) {
  weekdays_xml <- c(mon = "Monday", tue = "Tuesday", wed = "Wednesday", thu = "Thursday",
                    fri = "Friday", sat = "Saturday", sun = "Sunday")
  sb <- sprintf("      <StartBoundary>%s</StartBoundary>", start)
  switch(
    repeat_mode,
    once = c("    <TimeTrigger>", sb, "      <Enabled>true</Enabled>", "    </TimeTrigger>"),
    minutes = ,
    hourly = {
      iv <- if (identical(repeat_mode, "hourly")) sprintf("PT%dH", every) else sprintf("PT%dM", every)
      c("    <TimeTrigger>",
        "      <Repetition>", sprintf("        <Interval>%s</Interval>", iv),
        "        <StopAtDurationEnd>false</StopAtDurationEnd>", "      </Repetition>",
        sb, "      <Enabled>true</Enabled>", "    </TimeTrigger>")
    },
    daily = c("    <CalendarTrigger>", sb, "      <Enabled>true</Enabled>",
              "      <ScheduleByDay>", sprintf("        <DaysInterval>%d</DaysInterval>", every),
              "      </ScheduleByDay>", "    </CalendarTrigger>"),
    weekly = {
      d <- tolower(substr(days %||% "mon", 1L, 3L))
      bad <- setdiff(d, names(weekdays_xml))
      if (length(bad) > 0L) {
        rlang::abort(sprintf("Unknown weekday(s) in 'days': %s.", paste(bad, collapse = ", ")))
      }
      c("    <CalendarTrigger>", sb, "      <Enabled>true</Enabled>",
        "      <ScheduleByWeek>", sprintf("        <WeeksInterval>%d</WeeksInterval>", every),
        "        <DaysOfWeek>", sprintf("          <%s />", weekdays_xml[unique(d)]), "        </DaysOfWeek>",
        "      </ScheduleByWeek>", "    </CalendarTrigger>")
    },
    monthly = {
      d <- days %||% 1L
      if (!is.numeric(d) || anyNA(d) || any(d < 1 | d > 31 | d != round(d))) {
        rlang::abort("For monthly schedules 'days' must be day numbers 1-31.")
      }
      months <- c("January", "February", "March", "April", "May", "June", "July",
                  "August", "September", "October", "November", "December")
      c("    <CalendarTrigger>", sb, "      <Enabled>true</Enabled>",
        "      <ScheduleByMonth>",
        "        <DaysOfMonth>", sprintf("          <Day>%d</Day>", as.integer(unique(d))), "        </DaysOfMonth>",
        "        <Months>", sprintf("          <%s />", months), "        </Months>",
        "      </ScheduleByMonth>", "    </CalendarTrigger>")
    },
    logon = c("    <LogonTrigger>", "      <Enabled>true</Enabled>",
              sprintf("      <UserId>%s</UserId>", xml_escape(user)), "    </LogonTrigger>")
  )
}

schedule_user <- function() {
  dom <- Sys.getenv("USERDOMAIN")
  usr <- Sys.getenv("USERNAME")
  if (!nzchar(usr)) usr <- Sys.info()[["user"]]
  if (nzchar(dom)) paste0(dom, "\\", usr) else usr
}

# Quote one command-line argument for the Windows C runtime: only when it has
# spaces, and with trailing backslashes doubled so they cannot escape the
# closing quote ("\\winrpa\\" would otherwise swallow it).
schedule_quote_arg <- function(x) {
  if (!grepl("[[:space:]\"]", x)) {
    return(x)
  }
  x <- gsub("\"", "\\\"", x, fixed = TRUE)
  x <- sub("(\\\\+)$", "\\1\\1", x)
  paste0("\"", x, "\"")
}


schedule_run_schtasks <- function(args) {
  quoted <- vapply(args, schedule_quote_arg, character(1L), USE.NAMES = FALSE)
  out <- suppressWarnings(system2("schtasks", quoted, stdout = TRUE, stderr = TRUE))
  status <- attr(out, "status") %||% 0L
  list(status = as.integer(status), output = as.character(out))
}

#' Run a script on a schedule with the Windows Task Scheduler
#'
#' Registers a task that runs an R script (for example one written by
#' [rpa_record_stop()] or [rpa_flow_emit()]) with `Rscript` at a set time,
#' repeatedly, or at log-on. Tasks live in the Task Scheduler folder
#' `\winrpa\`, so `rpa_schedule_list()` and `rpa_schedule_remove()` only see
#' and touch winrpa's own tasks.
#'
#' The task runs as you, **only while you are logged on**, in your desktop
#' session: desktop automation needs an unlocked interactive desktop, so a
#' locked or signed-out machine cannot run desktop steps (headless browser
#' steps do not mind). If the machine was asleep or off at the start time, the
#' task starts as soon as possible afterwards; a run still going when the next
#' one is due is not started twice.
#'
#' Output and errors are appended to `log`, a plain text file next to the
#' script by default. `dry_run = TRUE` returns the task definition and the
#' `schtasks` command without registering anything.
#'
#' @param script Path to the `.R` script to run.
#' @param name Task name (letters, digits, spaces, `.`, `_`, `-`). Defaults to
#'   the script's file name.
#' @param at When to start: a date-time (`POSIXct`) or a `"HH:MM"` time of day
#'   (today, or tomorrow for a one-off whose time has passed). Ignored for
#'   `repeat_mode = "logon"`.
#' @param repeat_mode One of `"once"`, `"minutes"`, `"hourly"`, `"daily"`,
#'   `"weekly"`, `"monthly"`, `"logon"`.
#' @param every Interval for repeating schedules: every `every` minutes,
#'   hours, days or weeks.
#' @param days For `"weekly"`, weekday names such as `c("mon", "thu")`; for
#'   `"monthly"`, day numbers such as `c(1, 15)`.
#' @param log Log file for the script's output, or `NULL` for none.
#' @param time_limit Hours after which a still-running script is stopped.
#' @param rscript Path to `Rscript.exe`; defaults to the running R's.
#' @param overwrite Replace an existing task of the same name.
#' @param dry_run If `TRUE`, register nothing; return what would be run.
#' @return `rpa_schedule()` invisibly returns a list with `task` (the full task
#'   path), `xml` (the task definition), `command` (the `schtasks` arguments)
#'   and `registered` (logical). `rpa_schedule_list()` returns a data.frame
#'   of winrpa's tasks (`task`, `next_run`, `status`, `last_run`,
#'   `last_result`, `command`), with zero rows when there are none.
#'   `rpa_schedule_remove()` and `rpa_schedule_run()` invisibly return `TRUE`.
#' @export
#' @examplesIf interactive() && .Platform$OS.type == "windows"
#' script <- tempfile(fileext = ".R")
#' writeLines('cat("hello from winrpa", format(Sys.time()), "\\n")', script)
#'
#' # See what would be registered, without touching the Task Scheduler
#' plan <- rpa_schedule(script, "hello", at = "08:30", repeat_mode = "daily", dry_run = TRUE)
#' cat(plan$xml, sep = "\n")
#'
#' # Every weekday morning at 08:30
#' rpa_schedule(script, "hello", at = "08:30", repeat_mode = "weekly",
#'              days = c("mon", "tue", "wed", "thu", "fri"))
#' rpa_schedule_list()
#' rpa_schedule_run("hello")      # run it now
#' rpa_schedule_remove("hello")
rpa_schedule <- function(script,
                         name = NULL,
                         at = Sys.time() + 60,
                         repeat_mode = c("once", "minutes", "hourly", "daily", "weekly", "monthly", "logon"),
                         every = 1L,
                         days = NULL,
                         log = sub("\\.[Rr]$", ".log", script),
                         time_limit = 2,
                         rscript = file.path(R.home("bin"), "Rscript.exe"),
                         overwrite = FALSE,
                         dry_run = FALSE) {
  repeat_mode <- match.arg(repeat_mode)
  if (!is.character(script) || length(script) != 1L || is.na(script) || !file.exists(script) || dir.exists(script)) {
    rlang::abort("'script' must be the path of an existing .R file.")
  }
  script <- normalizePath(script, winslash = "/", mustWork = TRUE)
  if (is.null(name)) {
    name <- gsub("[^A-Za-z0-9 ._-]", "_", sub("\\.[Rr]$", "", basename(script)))
  }
  task <- schedule_task_path(name)
  if (!is.numeric(every) || length(every) != 1L || is.na(every) || every < 1 || every != round(every)) {
    rlang::abort("'every' must be a positive whole number.")
  }
  every <- as.integer(every)
  if (!is.numeric(time_limit) || length(time_limit) != 1L || is.na(time_limit) || time_limit <= 0) {
    rlang::abort("'time_limit' must be a positive number of hours.")
  }
  if (!is.logical(dry_run) || length(dry_run) != 1L || is.na(dry_run)) {
    rlang::abort("'dry_run' must be TRUE or FALSE.")
  }
  if (!isTRUE(dry_run) && .Platform$OS.type != "windows") {
    rlang::abort("rpa_schedule() needs the Windows Task Scheduler.")
  }
  if (!is.character(rscript) || length(rscript) != 1L || is.na(rscript) || !nzchar(rscript)) {
    rlang::abort("'rscript' must be the path of Rscript.exe.")
  }
  if (!isTRUE(dry_run) && grepl("[/\\\\]", rscript) && !file.exists(rscript)) {
    rlang::abort(sprintf("Rscript not found at '%s'.", rscript))
  }
  if (!is.null(log) && (!is.character(log) || length(log) != 1L || is.na(log) || !nzchar(log))) {
    rlang::abort("'log' must be NULL or a single file path.")
  }

  start <- if (identical(repeat_mode, "logon")) format(Sys.time(), "%Y-%m-%dT%H:%M:%S") else schedule_start(at, repeat_mode)
  user <- schedule_user()
  # A bare program name is left for PATH lookup; paths are made absolute.
  rs <- if (grepl("[/\\\\]", rscript)) win_path(normalizePath(rscript, winslash = "/", mustWork = FALSE)) else rscript
  sc <- win_path(script)
  if (is.null(log)) {
    command <- rs
    arguments <- sprintf("\"%s\"", sc)
  } else {
    lg <- win_path(normalizePath(log, winslash = "/", mustWork = FALSE))
    # cmd /c ""exe" "script" >> "log" 2>&1": cmd strips the outer quotes.
    command <- "cmd.exe"
    arguments <- sprintf("/d /c \"\"%s\" \"%s\" >> \"%s\" 2>&1\"", rs, sc, lg)
  }
  limit_min <- max(1L, as.integer(round(time_limit * 60)))

  xml <- c(
    "<?xml version=\"1.0\" encoding=\"UTF-16\"?>",
    "<Task version=\"1.2\" xmlns=\"http://schemas.microsoft.com/windows/2004/02/mit/task\">",
    "  <RegistrationInfo>",
    sprintf("    <Author>%s</Author>", xml_escape(user)),
    sprintf("    <Description>%s</Description>", xml_escape(sprintf("winrpa: Rscript %s", sc))),
    "  </RegistrationInfo>",
    "  <Triggers>",
    schedule_trigger_xml(repeat_mode, start, every, days, user),
    "  </Triggers>",
    "  <Principals>",
    "    <Principal id=\"Author\">",
    sprintf("      <UserId>%s</UserId>", xml_escape(user)),
    "      <LogonType>InteractiveToken</LogonType>",
    "      <RunLevel>LeastPrivilege</RunLevel>",
    "    </Principal>",
    "  </Principals>",
    "  <Settings>",
    "    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>",
    "    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>",
    "    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>",
    "    <StartWhenAvailable>true</StartWhenAvailable>",
    "    <AllowStartOnDemand>true</AllowStartOnDemand>",
    "    <Enabled>true</Enabled>",
    sprintf("    <ExecutionTimeLimit>PT%dM</ExecutionTimeLimit>", limit_min),
    "  </Settings>",
    "  <Actions Context=\"Author\">",
    "    <Exec>",
    sprintf("      <Command>%s</Command>", xml_escape(command)),
    sprintf("      <Arguments>%s</Arguments>", xml_escape(arguments)),
    sprintf("      <WorkingDirectory>%s</WorkingDirectory>", xml_escape(win_path(dirname(script)))),
    "    </Exec>",
    "  </Actions>",
    "</Task>"
  )
  xml_file <- tempfile("winrpa_task_", fileext = ".xml")
  args <- c("/Create", "/TN", task, "/XML", win_path(xml_file), if (isTRUE(overwrite)) "/F")
  out <- list(task = task, xml = xml, command = c("schtasks", args), registered = FALSE)
  if (isTRUE(dry_run)) {
    return(invisible(out))
  }

  # Task Scheduler wants the XML as UTF-16 with a byte-order mark.
  body <- iconv(paste(xml, collapse = "\r\n"), from = "UTF-8", to = "UTF-16LE", toRaw = TRUE)[[1L]]
  writeBin(c(as.raw(c(0xFF, 0xFE)), body), xml_file)
  on.exit(unlink(xml_file), add = TRUE)
  res <- schedule_run_schtasks(args)
  if (res$status != 0L) {
    rlang::abort(c(
      sprintf("schtasks could not create task '%s'.", task),
      i = paste(res$output, collapse = " "),
      i = if (!isTRUE(overwrite)) "If the task already exists, use overwrite = TRUE." else NULL
    ))
  }
  out$registered <- TRUE
  invisible(out)
}

#' @rdname rpa_schedule
#' @export
rpa_schedule_list <- function() {
  empty <- data.frame(
    task = character(), next_run = character(), status = character(),
    last_run = character(), last_result = character(), command = character(),
    stringsAsFactors = FALSE
  )
  if (.Platform$OS.type != "windows") {
    return(empty)
  }
  res <- schedule_run_schtasks(c("/Query", "/TN", schedule_folder, "/FO", "CSV", "/V"))
  if (res$status != 0L || length(res$output) < 2L) {
    return(empty)
  }
  df <- tryCatch(
    utils::read.csv(text = res$output, stringsAsFactors = FALSE, check.names = FALSE),
    error = function(e) NULL
  )
  if (is.null(df) || nrow(df) == 0L || ncol(df) < 9L) {
    return(empty)
  }
  # Column names follow the Windows display language; positions do not.
  # schtasks /V /FO CSV: 1 HostName, 2 TaskName, 3 Next Run Time, 4 Status,
  # 5 Logon Mode, 6 Last Run Time, 7 Last Result, 8 Author, 9 Task To Run.
  df <- df[df[[2L]] != names(df)[2L], , drop = FALSE]
  out <- data.frame(
    task = as.character(df[[2L]]),
    next_run = as.character(df[[3L]]),
    status = as.character(df[[4L]]),
    last_run = as.character(df[[6L]]),
    last_result = as.character(df[[7L]]),
    command = as.character(df[[9L]]),
    stringsAsFactors = FALSE
  )
  out <- out[startsWith(out$task, schedule_folder), , drop = FALSE]
  # /V repeats a task once per trigger; keep one row per task.
  out <- out[!duplicated(out$task), , drop = FALSE]
  rownames(out) <- NULL
  out
}

#' @rdname rpa_schedule
#' @export
rpa_schedule_remove <- function(name, dry_run = FALSE) {
  task <- schedule_task_path(name)
  args <- c("/Delete", "/TN", task, "/F")
  if (isTRUE(dry_run)) {
    return(invisible(c("schtasks", args)))
  }
  if (.Platform$OS.type != "windows") {
    rlang::abort("rpa_schedule_remove() needs the Windows Task Scheduler.")
  }
  res <- schedule_run_schtasks(args)
  if (res$status != 0L) {
    rlang::abort(c(sprintf("schtasks could not delete task '%s'.", task), i = paste(res$output, collapse = " ")))
  }
  invisible(TRUE)
}

#' @rdname rpa_schedule
#' @export
rpa_schedule_run <- function(name) {
  task <- schedule_task_path(name)
  if (.Platform$OS.type != "windows") {
    rlang::abort("rpa_schedule_run() needs the Windows Task Scheduler.")
  }
  res <- schedule_run_schtasks(c("/Run", "/TN", task))
  if (res$status != 0L) {
    rlang::abort(c(sprintf("schtasks could not run task '%s'.", task), i = paste(res$output, collapse = " ")))
  }
  invisible(TRUE)
}
