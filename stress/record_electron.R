# Record one procedure in CardioSys Electron with winrpa's DOM recorder, then turn the
# recording into a script that loops over stress/data/run_list.csv.
#
#   Rscript stress/record_electron.R            record, write stress/recorded/electron_*.R
#
# The DOM recorder sees page events, so a script can drive the recording (the desktop recorder
# ignores injected input on purpose and needs a person's real keyboard and mouse).
# Native windows (Electron's message boxes and Save As) are outside the page, so the recording
# does not contain them; the report says how the generated script copes.

suppressPackageStartupMessages(library(winrpa))
args0 <- commandArgs(FALSE)
root <- normalizePath(dirname(sub("^--file=", "", grep("^--file=", args0, value = TRUE)[1])),
                      winslash = "/")
for (f in list.files(file.path(root, "R"), full.names = TRUE)) source(f)

rec_dir <- file.path(root, "recorded")
dir.create(rec_dir, showWarnings = FALSE)
out_dir <- file.path(root, "out", "electron_recorded")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

cis_make_shortcuts(root, chaos = 0, seed = 11, fast = TRUE)
ctx <- cis_ctx("electron", out_dir, file.path(out_dir, "steps"))
ad <- electron_adapter()
proc <- "CP-2026-0001"

rec <- NULL
tryCatch({
  cis_launch_shortcut(ctx, root)
  ad$login(ctx)
  rpa_web_record_start(ctx$web)
  res <- cis_do_one(ctx, ad, proc)
  print(res)
  rec <- rpa_web_record_stop(ctx$web, file = file.path(rec_dir, "electron_recorded.R"))
}, finally = {
  if (!is.null(ctx$web)) try(rpa_web_close(ctx$web), silent = TRUE)
  cis_close_explorer(ctx)
  if (!is.null(ctx$pid)) try(tools::pskill(ctx$pid), silent = TRUE)
})

flow <- rpa_flow(rec)
cat("\n== recorded flow:", nrow(flow), "steps\n")
print(flow)

writeLines(rpa_flow_emit(flow), file.path(rec_dir, "electron_once.R"))

sugg <- rpa_flow_suggest_params(flow)
cat("\n== suggested parameters\n"); print(sugg)
pick <- sugg[sugg$value %in% proc, , drop = FALSE]
if (nrow(pick) == 0L) stop("The procedure number was not recorded as typed text.")
pick$name <- "proc_no"
flow_p <- rpa_flow_parameterize(flow, pick[1, ])
code <- rpa_flow_emit(flow_p, data = file.path(root, "data", "run_list.csv"), on_error = "skip")
writeLines(code, file.path(rec_dir, "electron_loop.R"))
cat("\nwrote", file.path(rec_dir, c("electron_once.R", "electron_loop.R")), sep = "\n  ")
