# E1: summarise <out>/clicks.csv from probe_run.R / run_matrix.sh.
#   Rscript stress/dpi/summarise.R <out-dir>
# Writes <out>/summary.csv: one row per scale x phase x robot x target x method, with hits out of
# 5 buttons, the mean and largest click error in physical pixels, and how the others ended.
args <- commandArgs(trailingOnly = TRUE)
out <- args[1]
d <- utils::read.csv(file.path(out, "clicks.csv"), stringsAsFactors = FALSE)
key <- c("scale", "phase", "robot", "robot_awareness", "target", "method")
g <- split(d, d[, key], drop = TRUE)
s <- do.call(rbind, lapply(g, function(x) {
  e <- x$err_phys_px[!is.na(x$err_phys_px)]
  data.frame(x[1, key], target_dpi = paste(unique(x$target_dpi), collapse = "/"), n = nrow(x), hit = sum(x$status == "hit"), miss = sum(x$status == "miss"),
             error = sum(x$status == "error"), no_press = sum(x$status == "no_press"),
             mean_err_phys = if (length(e)) round(mean(e), 1) else NA,
             max_err_phys = if (length(e)) max(e) else NA,
             landed = paste(unique(x$landed_on[x$status == "miss"]), collapse = " "),
             first_error = if (any(nzchar(x$message))) substr(x$message[nzchar(x$message)][1], 1, 90) else "")
}))
s <- s[order(s$phase, s$scale, s$robot, s$target, s$method), ]
utils::write.csv(s, file.path(out, "summary.csv"), row.names = FALSE)
options(width = 250)
print(s[, setdiff(names(s), "first_error")], row.names = FALSE)
