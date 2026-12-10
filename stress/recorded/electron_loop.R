library(winrpa)
sess <- rpa_web_connect(port = 9233L)
rows <- utils::read.csv("C:/Users/lauye/Downloads/winrpa/.claude/worktrees/winrpa-swot-analysis-80b674/stress/data/run_list.csv", colClasses = "character", check.names = FALSE, na.strings = character(), fileEncoding = "UTF-8-BOM")
invisible(rpa_run_log(reset = TRUE))
for (i in seq_len(nrow(rows))) {
  row <- rows[i, , drop = FALSE]
  rpa_step(sprintf("row %d", i), {
    rpa_web_type(sess, row$proc_no, css = "#proc-input", clear = TRUE)
    rpa_web_click(sess, css = "#search-btn")
    rpa_web_click(sess, css = "td:nth-of-type(4)")
    rpa_web_click(sess, css = "#open-btn")
    rpa_web_click(sess, xpath = "//button[normalize-space(.)=\"Procedure\"]")
    rpa_web_click(sess, xpath = "//button[normalize-space(.)=\"Haemodynamics\"]")
    rpa_web_click(sess, xpath = "//button[normalize-space(.)=\"Medications\"]")
    rpa_web_click(sess, xpath = "//button[normalize-space(.)=\"Reports\"]")
    rpa_web_click(sess, xpath = "//button[normalize-space(.)=\"Export PDF\"]")
    rpa_web_click(sess, xpath = "//button[normalize-space(.)=\"⌂ Home\"]")
  }, on_error = "skip")
}
rpa_web_close(sess)
print(rpa_run_log())
