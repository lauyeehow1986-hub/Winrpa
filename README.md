# winrpa

[![R-CMD-check](https://github.com/lauyeehow1986-hub/Winrpa/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/lauyeehow1986-hub/Winrpa/actions/workflows/R-CMD-check.yaml)

<!-- badges: start -->
[![GitHub Pages](https://img.shields.io/badge/docs-GitHub%20Pages-6366f1)](https://lauyeehow1986-hub.github.io/Winrpa/)
[![C++17](https://img.shields.io/badge/C%2B%2B-17%20%2F%20cpp11-38bdf8)](https://github.com/lauyeehow1986-hub/Winrpa)
[![License: MIT](https://img.shields.io/badge/License-MIT-34d399)](LICENSE)
<!-- badges: end -->

**Native Desktop UI Automation and Input Control for R** powered by pure C++17 and `cpp11` — zero Python, zero Java bridges, and zero runtime image dependencies.

**Interactive Documentation, Feature Matrix, Screenshots & Searchable API Explorer:**
[https://lauyeehow1986-hub.github.io/Winrpa/](https://lauyeehow1986-hub.github.io/Winrpa/)

![winrpa Live UIA and Multi-Mode Input Showcase](https://lauyeehow1986-hub.github.io/Winrpa/assets/live-notepad-automation.png)

## Key Features

- **Native C++17 Web Browser CDP Engine (`rpa_web_*`):** Launches or connects to Microsoft Edge / Google Chrome over built-in Windows WinHTTP WebSockets (`-lwinhttp`, zero extra R dependencies) with **CSS & XPath selectors**, trusted `Input.dispatchMouseEvent` / `Input.insertText`, true **`DOMContentLoaded` and XHR/fetch network-idle waits**, headless `<input type="file">` uploads (`DOM.setFileInputFiles`), lossless PNG screenshots, and UIA window handoff (`rpa_web_window()`).
- **Dedicated MTA COM UI Automation Worker:** Isolates `IUIAutomation` from R's STA GUI thread with server-side property filtering (`exact = TRUE`, `control_type`, `automation_id`), `FindFirstBuildCache` fast lookup, bounded `max_depth` BFS, `rpa_inspect_tree()`, post-scroll `rpa_click()` coordinate re-query, window lifecycle controls (`rpa_window_focus()`, `rpa_window_maximize()`, `rpa_window_minimize()`, `rpa_window_restore()`, `rpa_window_close()`), `rpa_focused()`, and `rpa_read_table()` (WinForms grids are read through MSAA, which is faster and does not crash .NET Framework apps).
- **Large Win32 Lists by Message (`rpa_listview_*`):** Reads, finds and selects rows of a `SysListView32` (WinForms `ListView`, Delphi `TListView`) by asking the control, not by walking one UIA element per row: 50,000 rows x 7 columns in about 6 s, from 64-bit R on 32-bit apps too.
- **Non-Stealing Background Desktop Messaging:** `rpa_post_click()` and `rpa_post_text()` send `WM_LBUTTONDOWN/UP` and UTF-16 `WM_CHAR` messages to occluded Win32 controls via `PostMessageW()` without moving the physical cursor or stealing focus (while locked Windows screens still require headless CDP `rpa_web_*()` because the Windows kernel isolates `Winlogon` from GUI rendering).
- **Multi-Mode Input Injection & RAII Chords:** Supports `auto`, `value`, grouped UTF-16 `unicode` surrogate pairs (`>= 2ms` yield for RichEditD2DPT), hardware `scancode`, transactional `paste`, and `secret = TRUE` masking.
- **Per-Monitor V2 DPI & VirtualDesk Mouse Control:** Handles negative multi-monitor coordinates cleanly via `MOUSEEVENTF_VIRTUALDESK` (`0..65535`) and queries `GetDpiForMonitor()`.
- **Non-Destructive Clipboard Transactions:** `rpa_with_clipboard()` snapshots and restores clipboard contents on exit even on error, backed by 5×15 ms retry locking (`ClipboardGuard`).
- **Global Kill-Switch & Low-Level Hook Telemetry:** Registers system-wide `Ctrl+Alt+F12` (`RegisterHotKey`) flipping a lock-free atomic abort flag, plus `WH_KEYBOARD_LL` ring buffer telemetry.
- **Two-Stage Desktop UIA & Web CDP Script Recorders (`rpa_record_*`, `rpa_web_record_*`):** Records desktop clicks (`WH_MOUSE_LL`), typing (`WH_KEYBOARD_LL`), and wheel scrolls via a lock-free ring buffer paired with an async MTA `ElementFromPoint` / `GetFocusedElement` UIA resolver (`Ctrl+Shift+F9` stop hotkey, RStudio/self PID filtering, `IsPassword` redaction, typo-aware keystroke coalescing, and ranked selectors), plus browser DOM recording over CDP (`rpa_web_record_start()` / `rpa_web_record_stop()`).
- **Deterministic Waits, Timeout Dumps & Window Capture:** Polls conditions every `<= 50ms` (`rpa_wait_for()`, `rpa_wait_window()`, `rpa_wait_find()`) with abort checks, dumps forensic `.log` + UIA trees on timeout (`options(winrpa.debug_dir = ...)`), and writes 24-bit BMP captures via `PrintWindow(PW_RENDERFULLCONTENT)` / `BitBlt`.
- **CRAN-Clean & Zero-Hang Lifecycle:** Zero new R package dependencies, pure C++17 JSON/Base64 codec, safe `pkgload::unload()` / reload, and clean teardown of COM workers and child browsers via `reg.finalizer(..., onexit = TRUE)` with portable non-Windows stubs.

## Headless Web CDP Example

```r
library(winrpa)

# Automate Edge/Chrome in the background without stealing cursor focus
sess <- rpa_web_launch(browser = "auto", headless = TRUE)

rpa_web_goto(sess, "https://example.org", wait = "load")
rpa_web_wait_network_idle(sess, idle_ms = 300L, timeout = 15)

heading <- rpa_web_text(sess, css = "h1")
rpa_web_screenshot(sess, path = "page.png", full_page = TRUE)
rpa_web_close(sess)
```

### One recording across browser and desktop apps

```r
sess <- rpa_web_launch(headless = FALSE)
rpa_record_start(web = sess)   # DOM steps in the browser + UIA steps everywhere else
# ... log in, download a report, open it in Excel, then press Ctrl+Shift+F9 ...
rec <- rpa_record_stop()       # one time-ordered flow, mode = "hybrid"
rpa_web_close(sess)

f <- rpa_flow_parameterize(rec$flow, rpa_flow_suggest_params(rec$flow))
rpa_flow_emit(f, data = "input.csv", on_error = "skip", file = "run.R")
```

Electron apps (VS Code, Obsidian, many in-house tools) are driven over the same CDP engine:
`app <- rpa_electron_launch("C:/path/App.exe")`, then any `rpa_web_*()` call.

### When UI Automation cannot see it, schedule it, or record from RStudio

```r
# Citrix, remote desktops and canvas apps: click by picture
rpa_click_image("ok_button.png", timeout = 10)
rpa_record_start(image_dir = "clicks")   # saves a patch per click; unnamed clicks replay by image

# Run a generated script every weekday at 08:30 (Windows Task Scheduler)
rpa_schedule("run.R", "daily-report", at = "08:30", repeat_mode = "weekly",
             days = c("mon", "tue", "wed", "thu", "fri"))
rpa_schedule_list()

# A 50,000-row Win32 list: ask the control, and refuse a row that has moved
grid <- rpa_find(rpa_window("Worklist", regex = TRUE), class_name = "SysListView32")
row <- rpa_listview_find(grid, "CP-2026-0003")
rpa_listview_select(grid, row, expect = "CP-2026-0003")

# Java Swing / AWT: UIA sees one pane; the Java Access Bridge sees the controls
root <- rpa_jab_window(rpa_window("CardioSys", class_name = "SunAwtFrame", regex = TRUE))
rpa_jab_set_text(rpa_jab_find(root, role = "text", name = "Procedure no."), "CP-2026-0003")
rpa_jab_click(rpa_jab_find(root, role = "push button", name = "Search"))
```

In RStudio, **Addins > Record actions (panel)** records, offers a CSV loop and inserts the code at
your cursor.

For advanced browser-only instrumentation you can also combine or swap in [chromote](https://rstudio.github.io/chromote/) / [selenider](https://ashbythorpe.github.io/selenider/), while keeping `winrpa` for native OS dialogs and Win32/WPF desktop workflows.

## Installation

```r
# Install development version from GitHub (requires Rtools on Windows)
remotes::install_github("lauyeehow1986-hub/Winrpa")
```

## Quick Start

```r
library(winrpa)

# Launch Notepad visibly (unlike base::system2(), which defaults to invisible = TRUE on Windows)
rpa_launch("notepad.exe")

win <- rpa_wait_for(
  function() tryCatch(rpa_window(class_name = "Notepad"), error = function(e) NULL),
  timeout = 5,
  interval = 0.05,
  label = "Notepad window"
)

editor <- tryCatch(
  rpa_find(win, control_type = "Document"),
  error = function(e) rpa_find(win, control_type = "Edit")
)

editor |>
  rpa_type("Hello from winrpa! (Unicode: café 日本語)\n", mode = "unicode") |>
  rpa_type("Hardware scancode test 123\n", mode = "scancode", delay_ms = 5L)

bmp <- tempfile(pattern = "notepad_", fileext = ".bmp")
rpa_screenshot(win, path = bmp)
```

## Capturing Fresh Live Screenshots

To replace `docs/assets/live-notepad-automation.png` with a fresh capture from your live Windows 11 desktop, run from the repository root in R or RStudio:

```r
source("docs/capture_screenshots.R")
```
