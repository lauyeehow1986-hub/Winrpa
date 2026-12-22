# E1: click the DPI probe's five buttons in five ways and measure where each click landed.
#
#   Rscript stress/dpi/probe_run.R --robot <mode> --scale <pct> --phase <fresh|live> --out <dir>
#                                  [--capture]
#
# --robot    the DPI awareness winrpa asks for in this R process: unaware, system,
#            per_monitor or per_monitor_v2 (winrpa's default). Windows lets a process set it
#            once, so each mode is its own R process.
# --phase    fresh: start the three probes, click, close them. start: only start them.
#            live: click the probes already running (started at another scale). stop: close them.
# --capture  save each button's picture as the image-click template (done once, at 100%).
# --templates  where the templates are kept (default <out>/templates).
#
# Each probe logs every mouse press in its own client coordinates with its DPI and button
# layout (probe.cpp). The error is the distance from the intended button's centre, in the
# probe's pixels and converted to physical screen pixels. Appends one row per click to
# <out>/clicks.csv.

args <- commandArgs(trailingOnly = TRUE)
opt <- function(name, default = NULL) {
  i <- match(paste0("--", name), args)
  if (is.na(i)) default else args[i + 1L]
}
robot <- opt("robot", "per_monitor_v2")
scale_pct <- as.numeric(opt("scale", "100"))
phase <- opt("phase", "fresh")
out <- normalizePath(opt("out"), winslash = "/", mustWork = TRUE)
capture <- "--capture" %in% args
here <- normalizePath(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])),
                      winslash = "/")

options(winrpa.dpi_awareness = robot)
suppressPackageStartupMessages(library(winrpa))
aw <- rpa_try_enable_dpi_awareness()
tpl_dir <- opt("templates", file.path(out, "templates"))
dir.create(tpl_dir, showWarnings = FALSE)

targets <- c(unaware = "unaware", system = "system", pmv2 = "per_monitor")
buttons <- c("Alpha", "Bravo", "Charlie", "Delta", "Echo")
methods <- c("uia_mouse", "coords", "image", "ocr", "post")
log_file <- function(t) file.path(out, sprintf("probe-%s.jsonl", t))

read_log <- function(t) {
  f <- log_file(t)
  if (!file.exists(f)) return(list())
  lapply(readLines(f, warn = FALSE), jsonlite::fromJSON)
}

probe_window <- function(t, timeout = 10) {
  rpa_wait_window(title = paste("DPI probe", targets[[t]]), timeout = timeout)
}

start_probe <- function(t) {
  exe <- file.path(here, "build", sprintf("dpi-probe-%s.exe", t))
  rpa_launch(exe, c("--log", shQuote(log_file(t)), "--x", "40", "--y", "40"))
  probe_window(t)
}

row <- function(...) {
  r <- data.frame(scale = scale_pct, phase = phase, robot = robot, robot_awareness = aw$awareness, ...)
  f <- file.path(out, "clicks.csv")
  utils::write.table(r, f, sep = ",", row.names = FALSE, col.names = !file.exists(f), append = file.exists(f))
}

centre <- function(i) c((i$left + i$right) / 2, (i$top + i$bottom) / 2)

if (phase %in% c("start", "stop")) {
  for (t in names(targets)) {
    if (phase == "start") start_probe(t) else try(rpa_window_close(probe_window(t, 3)), silent = TRUE)
  }
  cat(sprintf("probes %s\n", if (phase == "start") "started" else "closed"))
  quit(save = "no")
}

for (t in names(targets)) {
  win <- if (phase == "live") probe_window(t, 3) else start_probe(t)
  rpa_window_focus(win)
  Sys.sleep(0.5)
  for (m in methods) {
    for (b in buttons) {
      el <- rpa_find(win, name = b, control_type = "Button")
      info <- rpa_element_info(el)
      if (capture && m == "image") {
        rpa_screenshot(path = file.path(tpl_dir, sprintf("%s-%s.bmp", t, b)),
                       region = c(info$left, info$top, info$right - info$left, info$bottom - info$top))
      }
      before <- length(read_log(t))
      err <- tryCatch({
        switch(m,
          uia_mouse = rpa_click(el, method = "mouse"),
          coords = { p <- centre(info); rpa_mouse_click(p[1], p[2]) },
          image = rpa_click_image(file.path(tpl_dir, sprintf("%s-%s.bmp", t, b)), timeout = 3),
          ocr = rpa_click_text(b, region = win, timeout = 3),
          post = rpa_post_click(el))
        ""
      }, error = function(e) gsub("[\r\n]+", " ", conditionMessage(e)))
      # The press the probe logged for this click, if any.
      ev <- NULL
      t0 <- Sys.time()
      repeat {
        lg <- read_log(t)
        new <- if (length(lg) > before) lg[(before + 1L):length(lg)] else list()
        downs <- Filter(function(e) identical(e$event, "down"), new)
        if (length(downs)) { ev <- downs[[1]]; break }
        if (nzchar(err) || difftime(Sys.time(), t0, units = "secs") > 1.5) break
        Sys.sleep(0.05)
      }
      lay <- Filter(function(e) identical(e$event, "layout"), read_log(t))
      lay <- lay[[length(lay)]]
      bt <- lay$buttons[lay$buttons$name == b, ]
      cx <- (bt$l + bt$r) / 2
      cy <- (bt$t + bt$b) / 2
      # Physical screen pixels per probe pixel: the display scale over the probe's own scale.
      k <- (scale_pct / 100) / (lay$dpi / 96)
      if (is.null(ev)) {
        row(target = t, target_dpi = lay$dpi, method = m, button = b, status = if (nzchar(err)) "error" else "no_press",
            landed_on = NA, err_app_px = NA, err_phys_px = NA, message = err)
      } else {
        d <- sqrt((ev$x - cx)^2 + (ev$y - cy)^2)
        row(target = t, target_dpi = lay$dpi, method = m, button = b,
            status = if (identical(ev$on, b)) "hit" else "miss", landed_on = ev$on,
            err_app_px = round(d, 1), err_phys_px = round(d * k, 1), message = err)
      }
      Sys.sleep(0.15)
    }
  }
  if (phase == "fresh") try(rpa_window_close(win), silent = TRUE)
}
cat(sprintf("probe run done: robot=%s (%s) scale=%s phase=%s\n", robot, aw$awareness, scale_pct, phase))
