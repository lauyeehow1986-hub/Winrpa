# E1: what one robot DPI mode sees, with the DPI probes already open (no clicks).
#   Rscript stress/dpi/coords_check.R --robot <mode> --out <dir>
# Appends to <out>/coords.csv: the virtual-desktop size winrpa reads, the size of a full-screen
# capture, and the UIA rectangle of each probe's Alpha button, so the three can be compared
# between robot modes at the same display scale.
args <- commandArgs(trailingOnly = TRUE)
opt <- function(name, default = NULL) {
  i <- match(paste0("--", name), args)
  if (is.na(i)) default else args[i + 1L]
}
robot <- opt("robot", "per_monitor_v2")
out <- normalizePath(opt("out"), winslash = "/", mustWork = TRUE)
options(winrpa.dpi_awareness = robot)
suppressPackageStartupMessages(library(winrpa))
rpa_try_enable_dpi_awareness()
m <- rpa_display_metrics()
shot <- rpa_screenshot(path = file.path(out, sprintf("screen-%s.bmp", robot)))
# BMP header: width and height are little-endian int32 at bytes 19-26.
hdr <- readBin(file.path(out, sprintf("screen-%s.bmp", robot)), "raw", 26)
bmp_w <- readBin(hdr[19:22], "integer", size = 4, endian = "little")
bmp_h <- abs(readBin(hdr[23:26], "integer", size = 4, endian = "little"))
rows <- lapply(c(unaware = "unaware", system = "system", pmv2 = "per_monitor"), function(t) {
  win <- rpa_wait_window(title = paste("DPI probe", t), timeout = 5)
  i <- rpa_element_info(rpa_find(win, name = "Alpha", control_type = "Button"))
  data.frame(robot = robot, awareness = m$dpi_awareness, virtual_w = m$virtual_desktop$virtual_w, virtual_h = m$virtual_desktop$virtual_h,
             monitor_dpi = m$monitors$dpi_x[1],
             capture_w = bmp_w, capture_h = bmp_h, target = t,
             alpha_left = i$left, alpha_top = i$top, alpha_right = i$right, alpha_bottom = i$bottom)
})
r <- do.call(rbind, rows)
f <- file.path(out, "coords.csv")
utils::write.table(r, f, sep = ",", row.names = FALSE, col.names = !file.exists(f), append = file.exists(f))
print(r, row.names = FALSE)
