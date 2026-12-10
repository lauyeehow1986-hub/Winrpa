# Run the script winrpa generated from a recording (stress/recorded/electron_loop.R) against
# CardioSys Electron over the whole run list.
#
#   Rscript stress/replay_electron.R as-recorded   the generated code, unchanged
#   Rscript stress/replay_electron.R edited        plus the two lines a developer adds by hand:
#                                                  answer warnings after the Reports tab, and
#                                                  fill in the native Save As after Export
#
# The recording was made on CP-2026-0001, which shows no in-page warnings, and a DOM recording
# cannot contain Electron's native Save As window, so "as-recorded" is expected to save nothing.

suppressPackageStartupMessages(library(winrpa))
args0 <- commandArgs(FALSE)
root <- normalizePath(dirname(sub("^--file=", "", grep("^--file=", args0, value = TRUE)[1])),
                      winslash = "/")
for (f in list.files(file.path(root, "R"), full.names = TRUE)) source(f)
mode <- match.arg(commandArgs(TRUE)[1] %|na|% "edited", c("as-recorded", "edited"))

out_dir <- file.path(root, "out", paste0("electron_replay_", mode))
unlink(out_dir, recursive = TRUE)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

code <- readLines(file.path(root, "recorded", "electron_loop.R"), encoding = "UTF-8")
if (mode == "edited") {
  after <- function(code, pattern, line) {
    i <- grep(pattern, code, fixed = TRUE)
    stopifnot(length(i) == 1L)
    append(code, line, after = i)
  }
  code <- after(code, '"Reports\\"', "    cis_answer_all(ctx)  # added by hand")
  code <- after(code, '"Export PDF\\"',
                '    cis_save_as(ctx, file.path(out_dir, paste0(row$proc_no, "_cath_report.pdf")))  # added by hand')
  writeLines(code, file.path(root, "recorded", "electron_loop_edited.R"))
}
# The generated script ends by closing its session; keep the run log it prints.
code <- sub("^print\\(rpa_run_log\\(\\)\\)$", "run_log <- rpa_run_log()", code)

cis_make_shortcuts(root, chaos = 0, seed = 11, fast = TRUE)
ctx <- cis_ctx("electron", out_dir, file.path(out_dir, "steps"))
ad <- electron_adapter()
started <- Sys.time()
env <- new.env()
env$ctx <- ctx
env$out_dir <- out_dir
tryCatch({
  cis_launch_shortcut(ctx, root)
  ad$login(ctx)
  # Each row gets at most 60 s; an as-recorded run can sit behind a native dialog.
  eval(parse(text = code, encoding = "UTF-8"), envir = env)
}, finally = {
  if (!is.null(ctx$web)) try(rpa_web_close(ctx$web), silent = TRUE)
  cis_close_explorer(ctx)
  if (!is.null(ctx$pid)) try(tools::pskill(ctx$pid), silent = TRUE)
})

log <- env$run_log
pdfs <- list.files(out_dir, "\\.pdf$", full.names = TRUE)
ok_pdf <- vapply(pdfs, function(p) identical(readBin(p, "raw", 5L), charToRaw("%PDF-")), logical(1))
ev <- cis_events("electron", started)
saved <- if (nrow(ev)) sum(ev$event == "saved") else 0L
cat(sprintf("\n== %s replay: %d rows, %d ok steps, %d failed; %d PDFs on disk (%d valid), app logged %d saves\n",
            mode, nrow(log), sum(log$status == "ok"), sum(log$status != "ok"),
            length(pdfs), sum(ok_pdf), saved))
print(log[, intersect(c("label", "status", "elapsed_sec", "error"), names(log))])
utils::write.csv(log, file.path(out_dir, "run_log.csv"), row.names = FALSE)
