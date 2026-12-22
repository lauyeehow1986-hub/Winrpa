# CardioSys stress test: results

winrpa was run against several builds of the same synthetic cardiology information system
(see [DESIGN.md](DESIGN.md)): **Electron** (driven over CDP, with native dialogs over UI Automation),
**plain Win32 C++**, **Object Pascal** built twice (Lazarus LCL and Delphi 13 Community Edition
VCL), **WPF** on .NET 10, a **WinForms host with an embedded WebView2** page, and **Qt 6 Widgets**
in C++. The WebView2
build was driven two ways: over CDP, and over UI Automation alone. The last two builds came out of
a framework survey, [Windows UI frameworks for winrpa testing](../reports/Windows%20UI%20frameworks%20for%20winrpa%20testing.md),
which ranks the stacks hospital software actually runs on. The Qt build is the first one from the
follow-up survey of app types not yet covered.

Each run does the following for every procedure number in `data/run_list.csv`:
1. Double-click the app's shortcut in Explorer.
2. Log in and wait out the random splash.
3. Search for the procedure, open the patient, and click through Procedure, Haemodynamics,
   Medications and Reports.
4. Answer every warning that appears. These are "Record not filled", "Unsigned report" and the
   random "Session will expire".
5. Export the PDF, fill in the native Save As, answer "replace?" when it appears, and go Home.

The runner checks its own result against the event log each app writes, so a "saved" that never
happened shows up as a mismatch. All data is synthetic.

## Results

The run list has 12 rows per app. One of them, `CP-2026-9999`, doesn't exist on purpose, so every
full run should end with 11 ok and 1 not found.

| Run | App | ok / not found / failed | Dialogs answered | Retried steps | Log mismatches | Valid PDFs | Mean s/row |
|---|---|---|---|---|---|---|---|
| chaos 0.3, seed 5 | Lazarus | 11 / 1 / 0 | 34 | 0 | 0 | 11 | 3.2 |
| chaos 0.3, seed 7 | Electron | 11 / 1 / 0 | 33 | 0 | 0 | 11 | 3.3 |
| chaos 0.3, seed 9 | Win32 | 11 / 1 / 0 | 34 (incl. 3 "replace?") | 0 | 0 | 11 | 3.0 |
| chaos 0.3, seed 13 | **Delphi 13 CE** (IDE still open) | 11 / 1 / 0 | 32 | 0 | 0 | 11 | 10.6 |
| chaos 0.3, seed 21, `--answer-no-once` | Win32 | 11 / 1 / 0 | 40 | 1 | 0 | 11 | 3.0 |
| chaos 0.3, seed 21, `--answer-no-once` | Lazarus | 11 / 1 / 0 | 44 | 1 | 0 | 11 | 3.3 |
| chaos 0.3, seed 21, `--answer-no-once` | Electron | 11 / 1 / 0 | 38 | 1 | 0 | 11 | 3.3 |
| chaos 0.4, seed 31 | Win32 | 11 / 1 / 0 | 44 | 0 | 0 | 11 | 3.1 |
| chaos 0.4, seed 31 | Lazarus | 11 / 1 / 0 | 52 | 0 | 0 | 11 | 3.5 |
| chaos 0.4, seed 31 | Electron | 11 / 1 / 0 | 43 | 0 | 0 | 11 | 3.4 |
| chaos 0.4, seed 31 | Delphi 13 CE | 11 / 1 / 0 | 40 | 0 | 0 | 11 | 3.7 |
| chaos 0.3, seed 31, 2 rounds | **WPF** (.NET 10) | 22 / 2 / 0 | 65 | 0 | 0 | 22 | 6.1 |
| chaos 0.4, seed 31, 2 rounds | WPF | 22 / 2 / 0 | 80 | 0 | 0 | 22 | 6.5 |
| chaos 0.3, seed 31, 2 rounds | **WebView2 over CDP** | 22 / 2 / 0 | 65 | 0 | 0 | 22 | 4.5 |
| chaos 0.4, seed 31, 2 rounds | WebView2 over CDP | 22 / 2 / 0 | 80 | 0 | 0 | 22 | 4.7 |
| chaos 0.3, seed 31, 2 rounds | **WebView2 over UIA only** | 22 / 2 / 0 | 66 | 0 | 0 | 22 | 4.8 |
| chaos 0.4, seed 31, 2 rounds | WebView2 over UIA only | 22 / 2 / 0 | 80 | 0 | 0 | 22 | 5.0 |
| chaos 0.3, seed 31, 2 rounds | **Qt 6 Widgets**, shell Save As | 22 / 2 / 0 | 80 (incl. 17 "replace?") | 0 | 0 | 22 | 3.7 |
| chaos 0.4, seed 31, 2 rounds | Qt 6 Widgets, shell Save As | 22 / 2 / 0 | 92 (incl. 22 "replace?") | 0 | 0 | 22 | 3.7 |
| chaos 0.3, seed 31, 2 rounds | **Qt 6 Widgets, Qt's own QFileDialog** | 22 / 2 / 0 | 80 (incl. 17 "replace?") | 0 | 0 | 22 | 2.8 |
| chaos 0.4, seed 31, 2 rounds | Qt 6 Widgets, QFileDialog | 22 / 2 / 0 | 92 (incl. 22 "replace?") | 0 | 0 | 22 | 3.0 |
<!-- RESULTS -->

### S-pass: 9 rounds per build

The S-pass bar (see `reports/Uncovered Windows app types for winrpa.md`) asks for about 100 found
rows with no failure: with 0 failures in n rows, the 95% upper bound on the failure rate is about
3/n. It also asks for 0 log mismatches, every PDF valid, and no step retried more than once.
`run_stress.R all 9 --fast --chaos 0.4 --seed 21`; chaos 0.4 means about 4 in 10 tab changes
and exports raise the session warning.

| App | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Verdict |
|---|---|---|---|---|---|---|---|
| Win32 | 99 / 9 / 0 | 417 | 0 | 0 | 99 | 4.1 / 5.4 | pass, failure rate < 3.0% |
| Lazarus | 99 / 9 / 0 | 421 | 0 | 0 | 99 | 4.3 / 5.3 | pass, < 3.0% |
| Electron (CDP+UIA) | 99 / 9 / 0 | 408 | 0 | 0 | 99 | 4.1 / 6.7 | pass, < 3.0% |
| WPF | 99 / 9 / 0 | 409 | 0 | 0 | 99 | 10.6 / 23.8 | pass, < 3.0% |
| WebView2 (CDP+UIA) | 99 / 9 / 0 | 409 | 0 | 0 | 99 | 3.8 / 5.2 | pass, < 3.0% |
| Qt 6 Widgets | 99 / 9 / 0 | 417 | 0 | 0 | 99 | 7.0 / 9.8 | pass, < 3.0% |

The first WebView2 run stopped in round 9, after 96 rows (88 ok, 8 not found, 0 failed). A
console window from another program opened over the next click point. winrpa's covered-click
check refused to click through it and stopped the run, as designed (item 9 below). Run again on
its own with the same seed, WebView2 passed (the row above).

The WPF rows above were run before winrpa fixes 10 and 11. Rerun on the committed build with the
same seed, they came out the same: 22 / 2 / 0 at both chaos levels, 73 and 80 dialogs, 0 retries,
0 log mismatches, 22 valid PDFs each. The rows took about twice as long (12.0 and 12.4 s), but a
no-chaos WPF run timed the same on the old and new builds (11.4–11.6 s against 11.0–11.2 s), and a
WebView2 run on the unchanged new build had slowed in the same hour. The slowdown came from the
machine, not from winrpa. The cause wasn't found: CPU was idle, the laptop was on mains power at
full clock, and no test apps were left running.

The first chaos 0.4 attempt failed from Win32 row 2 on, and the later apps never got past the
shortcut double-click. A Windows firewall prompt for an unrelated program came up mid-run and
dimmed the screen, and winrpa's mouse clicks went into the dimming layer (fixed, item 9 below). With the prompt answered, the same seed ran clean on all four
builds: 179 dialogs answered, 44 PDFs, no retries.

`--answer-no-once` answers **No** to the first "Record not filled" warning. The app then cancels
the tab change, the step's check fails, and the runner retries it and answers Yes. That accounts
for the single retried step in each of those runs. The runner doesn't clear its output folders, so
these reruns also met Windows' own "already exists. Replace it?" prompt for each PDF and answered
Yes. The log kept for Electron shows all 11.

### Delphi vs. Lazarus: same source, slower UIA, small effect per row
The Delphi build passed first time with no script changes: same UIA tree, same unnamed edits,
same invisible TStringGrid and TSpeedButtons. The first Delphi run averaged 10.6 s per row against
3.3 s for Lazarus. That run was made with the Delphi IDE still open and loading the machine, and
at chaos 0.4 with the IDE closed Delphi averaged 3.7 s against 3.5 s. A probe on the logged-in
main window (16 elements, 5 runs each, IDE closed) still shows the VCL answering slower:

| | `rpa_find_all(main)` | `rpa_find(main, name = "Search")` | `rpa_windows()` |
|---|---|---|---|
| Lazarus (LCL) | 0.020 s | 0.018 s | 0.052 s |
| Delphi (VCL) | 0.110 s | 0.100 s | 0.052 s |

Desktop-wide enumeration costs the same. Queries *inside* the VCL window are about 5× slower,
because the VCL's accessibility provider answers each property request cross-process. On this
small form that is about 0.2 s per row. On a real Delphi CIS with hundreds of controls per
screen it would add up, so find each control once per screen and reuse it. A UIA cache request
would help more; winrpa doesn't make one yet.

### Recorded, not hand-written: Electron

`record_electron.R` records one procedure with `rpa_web_record_start()`. winrpa then turns the
recording into a loop over the run list: `rpa_flow()`, `rpa_flow_suggest_params()`,
`rpa_flow_parameterize()` and `rpa_flow_emit(data =)`. The results are in
[recorded/electron_loop.R](recorded/electron_loop.R).
`replay_electron.R` runs that loop against the app.

| Replay | Rows ok | Valid PDFs | What happened |
|---|---|---|---|
| as generated | 1 of 12 "ok" | 0 | Row 1 reports ok but saves nothing: the native Save As window is not part of a DOM recording, so it stays open. From row 2 on, an in-page warning covers the page and every click waits out its 10 s actionability check. |
| plus 2 hand-added lines | 11 of 12 (+1 not found, skipped) | 11 | `cis_answer_all(ctx)` after the Reports tab, and `cis_save_as(ctx, path)` after Export PDF. |

The desktop recorder couldn't be tried the same way. Its hooks drop input flagged as injected
(`LLKHF_INJECTED`), and both a script and computer use inject their input. A desktop recording
needs a person at the keyboard.

### WPF: the tree is all there, in awkward shapes
WPF exposes nearly every control to UIA, which still left six things to handle in
[R/wpf.R](R/wpf.R):
- **Rows are named after their .NET type** (`CardioSysWpf.ProcRow`), and a click at a row's centre
  lands in the filler past the last column, which selects nothing. The adapter clicks the cell
  named with the procedure number instead.
- **"Record not filled" is an in-window overlay**: Text plus Buttons inside the main window, with
  no `#32770` and no window of its own.
- **Export PDF lives only on a menu** whose items open in a separate "Popup" window. The popup
  fades in, and a click before the fade ends falls through to the window behind. The adapter
  waits 0.3 s.
- **Home is an icon-only button** with a tooltip and no UIA name. It is found as the first
  unnamed, enabled Button on the toolbar.
- **Owned dialogs (Save As, message boxes) sit inside the main window's UIA subtree.** A search
  scoped to the main window can therefore match a control in the Save As dialog. In one early run
  a Save As was left open, the next row's typing went into its file list, renamed a folder in
  Documents, and stopped at Windows' "Confirm Folder Replace" prompt. The run was stopped, the
  prompt was cancelled (nothing was renamed or merged), and the runner gained
  `cis_guard_dialogs()`: it refuses to type while any dialog of the app is open, and stops on any
  dialog that isn't on its list of known prompts. winrpa itself crashed or hung once while reading
  that shell prompt's tree. That hasn't been reproduced or root-caused.
- **.NET's own overwrite prompt** has the same title as the Save As ("Save report as"), so the
  runner tells them apart by the file-name box (AutomationId `1001`), which only the Save As has.

Building with `InvariantGlobalization` on made the WPF app crash at start-up, so it is off.

### WebView2: two ways in, one winrpa bug
The WebView2 build is a WinForms window (menu, status bar) hosting the Electron build's page, with
a small `window.cis` bridge over `chrome.webview.postMessage`. That makes it a close model of
Oracle Health PowerChart's embedded MPages and of Epic Hyperdrive.
- **Over CDP** (`webview2`), the host starts with `--remote-debugging-port`, and the unchanged
  Electron adapter drove it: `rpa_web_connect()` for the page, UIA for Save As and message boxes.
- **Over UIA only** (`webview2-uia`, [R/webview2.R](R/webview2.R)), which is the realistic case
  for a product that won't open a debugging port. Chromium maps the DOM well: element ids become
  AutomationIds (`proc-input`, `login-btn`), labels name their inputs, table cells are DataItems
  named by their text, and hidden views leave the tree. The in-page modal (`role="dialog"`) is a
  UIA **Window** with no HWND, named by its text. The adapter scopes every search to the page's
  Document element (`RootWebArea`) so it can't reach the host's native dialogs by accident.

The first UIA run failed every row: winrpa refused every mouse click on the page (fix 10 below).
After the fix, the first diagnosis was slowed by failure dumps that stopped above the page
(fix 11).

### Qt 6 Widgets: no Win32 controls, still easy
Qt was the first pick of the follow-up survey,
[Uncovered Windows app types for winrpa](../reports/Uncovered%20Windows%20app%20types%20for%20winrpa.md).
The build ([qt/](qt/README.md)) is one C++17 file against Qt 6.12 with MSVC. Qt draws every
control itself, so nothing in the window is a Win32 control, and UIA sees it only through Qt's
own bridge in `qwindows.dll`. The bridge turned out to be good, and the adapter
([R/qt.R](R/qt.R)) is the shortest one so far:
- **AutomationIds are the objectName chain**, e.g. `QApplication.MainWindow.pages.homePage.procEdit`.
  Any widget with an objectName, which every Designer form gives, can be found by id. The adapter
  matches the end of the chain, so it survives a renamed parent. The unnamed login edits and the
  icon-only Home button are found that way.
- **UIA ClassName is the Qt class**, not the Win32 window class: `QMainWindow`, `QMessageBox`,
  `QFileDialog`. The shared dialog code only knew `#32770`, so it now also answers
  `QMessageBox` windows (the "kind qt" rows in each run's dialog log) and fills in either kind of
  Save As. By default Qt shows the shell's Save As, so a `#32770` with the usual ids (`1001`, `1`,
  `2`). With `--qt-dialog` it is a `QFileDialog` with a `fileNameEdit`, Save and Cancel, and its
  "replace?" prompt is a `QMessageBox` with the same caption as the dialog.
- **The table is easy.** QTableView cells are DataItems named after their text, and clicking the
  procedure-number cell selects the row. Tabs are TabItems that `rpa_select()` switches, and the
  menu's items appear inside the main window's subtree as soon as the menu opens, with no fade to
  wait out (unlike WPF's popup).
- **Hidden pages leave the tree**, as with WPF and WebView2, so "Summary is gone" is a reliable
  check that the app went Home.

**One problem, in the test app, not in winrpa.** In the first smoke runs every row after the first
failed with "UIA subtree query failed". The app had died: it deleted the record tabs' child
widgets while walking the list of children, corrupted its heap and exited (`0xc0000374` in the
Application event log). Rebuilding each tab inside a fresh container widget fixed it. The finding
for winrpa is the message: once the window's process has gone, `rpa_find()` still reports a
failed UIA query instead of saying the process exited. That is noted, not fixed.

### WinForms: a 10,000-row grid decides everything
WinForms was task 1 of the follow-up survey. The build ([winforms/](winforms/Program.cs)) is one
C# file compiled three ways: .NET Framework 4.8; the same exe with the legacy accessibility
switches on (`Switch.UseLegacyAccessibilityFeatures[.2/.3/.4]`, standing in for an app built for
4.6/4.7); and .NET 10. A fourth run, `winforms-noscroll`, is the .NET 10 build with `--no-scroll`:
Search selects the matching row but leaves it scrolled out of view. The worklist is a
`DataGridView` with 10,000 rows, the procedure number is a `MaskedTextBox`, Export PDF is on a
ToolStrip drop-down and Home is an icon-only ToolStrip button. Controls carry their `Name`, which
WinForms gives UIA as the AutomationId.

**The grid sets the rules.** UIA lists all 10,000 rows and 60,000 cells, so any search whose
scope contains the grid visits them:
- An AutomationId search from the main window took about 3.2 s; scoped to the pane that holds the
  control, 0.01 s. A regex search over the window ran for more than 2 minutes.
- **On .NET Framework 4.8, touching cells killed the app.** A cell-name search scoped to the grid,
  a walk over its rows (`max_depth = 1`), and `GridPattern.GetItem` each ended with the app dying
  of a `StackOverflowException`, with or without the legacy switches. `GetItem` returned no cell
  even with 300 rows, or with the row headers shown. On .NET 10 the same calls are instant and safe:
  the new `rpa_grid_cell(grid, 9973, "Procedure no.")` returns the cell in under 0.01 s.
- **Since task 9, winrpa reads these grids through MSAA instead** (fix 27 below). On the 4.8 build
  `rpa_grid_cell(grid, 9973, "Procedure no.")` now returns the cell in 0.11 s and
  `rpa_read_table()` reads all 10,000 rows in 26 s, and the app lives. The adapter below was
  written before that and still leaves the 4.8 grid alone; its runs are unchanged.

So the adapter ([R/winforms.R](R/winforms.R)) looks every home-view control up once after login,
inside the panes that don't hold the grid, and keeps the elements. On the 4.8 builds it never
reads the grid: the status bar ("Found at row 9973. Open it.") says the search worked, and the
record header after Open says it was the right record. On .NET 10 it also reads the found row's
procedure-number cell with `rpa_grid_cell()`.

**Off-screen rows.** DataGridView cells have no ScrollItemPattern, so `rpa_scroll_into_view()`
could not bring the hidden row in `winforms-noscroll` into view. It now falls back to MSAA
`accSelect` through LegacyIAccessiblePattern, which makes the cell current and scrolls it into
view (fix 12 below); every noscroll row went through that path.

**UIA differences across the builds**

| | .NET 4.8 | 4.8 + legacy switches | .NET 10 |
|---|---|---|---|
| Grid cells (`GetItem`, scoped search, row walk) | app dies (StackOverflowException); `rpa_grid_cell()` and `rpa_read_table()` now go through MSAA | same | instant |
| Cell ScrollItemPattern | (not reached) | (not reached) | none; LegacyIAccessible select works |
| ToolStrip items | Buttons, no AutomationId; icon-only Home has no name | Home a Button; Report a MenuItem whose drop-down items are its children (no bounds until it opens) | as 4.8 |
| DateTimePicker (`fromDate`) | ComboBox named "From date", Value only | same | ComboBox with no name; Invoke, Value, ExpandCollapse (expands to a `DropDown` window) |
| MaskedTextBox | Edit, Value | same | same |

The legacy switches changed one thing, and it was enough to stop the first run at login: the
Report drop-down stopped being a Button. The adapter looked for the bar's one named Button and
found none. One direct launch without chaos still showed a Button, so the adapter now takes the
item named "Report" as either type and, for the MenuItem form, picks "Export PDF..." from its
children once they have bounds (the drop-down is open).

**The MaskedTextBox can be bypassed, and keystrokes can shift.** On all three builds, setting the
value through ValuePattern (`rpa_type(mode = "value")`) wrote `XY-ABCD-12` into a box whose mask
is `\C\P-0000-0000`: the mask only filters keystrokes. Typed keystrokes are filtered, but a
rejected character does not hold its place: typing `CP-20Z6-0003` gave `CP-2060-003_`, a
different procedure number. And a box whose mask is already full takes no keystrokes at all. The
first 9-round run failed every row after the first "No procedure found": the box still held
`CP-2026-9999`, typing the next number changed nothing, and every later search step failed. The
adapter now clicks into the box, selects all and deletes before typing, then reads the value back
before it clicks Search. A script that sets values through ValuePattern instead has to check the
mask's rules itself.

**Results.** Same S-pass settings as the table above (`run_stress.R <build> 9 --fast --chaos 0.4
--seed 21 --answer-no-once`), each build on its own.

| Build | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Verdict |
|---|---|---|---|---|---|---|---|
| .NET 4.8 | 99 / 9 / 0 | 410 | 1 | 0 | 99 | 4.9 / 7.1 | pass, < 3.0% |
| 4.8 + legacy switches | 99 / 9 / 0 | 403 | 1 | 0 | 99 | 5.1 / 6.8 | pass, < 3.0% |
| .NET 10 (`rpa_grid_cell`) | 99 / 9 / 0 | 403 | 2 | 0 | 99 | 6.9 / 11.4 | pass, < 3.0% |
| .NET 10 `--no-scroll` | 99 / 9 / 0 | 403 | 3 | 0 | 99 | 9.5 / 20.3 | pass, < 3.0% |

The no-scroll rows take longest because every found row is scrolled into view through MSAA
before its cell is read. The grid is read-only, so the survey's "edit a cell with F2" step does
not apply to this build.

### Dear PyGui: nothing for UIA, so OCR does the reading
Dear PyGui was task 2 of the follow-up survey. It draws everything itself with Dear ImGui on
DirectX 11, so UIA sees one window and no controls. The build ([dearpygui/](dearpygui/cardiosys_dpg.py))
is one Python file. Its adapter ([R/dearpygui.R](R/dearpygui.R)) uses only screen access:
`rpa_ocr()` and `rpa_find_text()` to read, `rpa_wait_image()` to find the icon-only Home button,
and mouse clicks and keystrokes to act. Every step is checked by reading the screen again: the
patient's name after Open, LVEF and cardiac output on Haemodynamics, the first drug on
Medications, and the status line after Save. In-page warnings are ImGui modals, which the adapter
finds by their text and answers by clicking the button word on the same line.

**ImGui needs a person-shaped mouse.** These were found while getting the first rows through:
- *A click counts only on an item that was hovered on an earlier frame.* A teleported mouse that
  goes down and up in the same frame does nothing. The adapter moves the mouse, waits 60 ms (a few
  frames), then clicks.
- *A modal opened in the same frame that closes another one is never shown.* In the app, answering
  the session warning and opening the Save dialog in one callback lost the dialog. The app now opens
  the next modal one frame later. Native apps don't have this; an ImGui app under test might.
- *The default 13 px bitmap font OCRs badly.* Names such as "Omar Pillai" were not read at all.
  The build loads Segoe UI at 18 px (`--font default` keeps the bitmap font).
- *Tooltips cover text.* After a hover-click on Home, its "Home" tooltip sat over the page title,
  so the check for "Procedure search" failed. The adapter moves the mouse away afterwards.

**What Windows OCR gets wrong on this screen.** "OK" reads as `0K`, so the button pattern is
`^[O0]K$`. "47 %" reads as `4796` (the % as 96, the space lost), so numbers are matched with an
optional `%` or `96` tail and nothing else, which still rejects 470 or 14.9. It reads a capital I as l
("Lina lyer"), so text checks let I, l and 1 stand for each other, still as whole words. It can
drop a long token outright: `CP-2026-0014_cath_report.pdf already exists` came back as "already
exists", so the line seemed to start 300 px to the right of the popup's buttons, the adapter
found no Yes under it, and the unanswered popup blocked every later row. Buttons are now looked
for across the popup's width, not under the first word read. And it splits words where two glyphs
nearly touch ("Haemodynami cs", "angi ogram"), which `rpa_find_text()` could not match (fix 13
below).

**A drawn popup sits on top of the page, and OCR reads both.** The adapter first built a popup's
text from every word in its rows, so it picked up grid cells beside the popup: "No procedure found"
arrived as "CP-2025-01495 M8856097 ... No procedure found", the runner's `^No procedure found` test
failed, and CP-2026-9999 timed out instead of ending as not found. It now keeps only the words
inside the popup's columns.

**F-pass figures.** The runner prints these for adapters that read the screen. *Label words* is a
separate check: on each view, one fresh OCR pass looks for that view's fixed labels ("Date of
birth", "Aortic pressure", "Report status" and so on) and counts the words found.

**Results.** `run_stress.R dearpygui 9 --fast --chaos 0.3 --seed 21 --answer-no-once`, the same
settings as the other 9-round runs apart from chaos 0.3, as the survey asks for this build.

| Run | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | p95 step | Label words read | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| 9 rounds, `--fast` | 99 / 9 / 0 | 364 | 2 | 0 | 99 | 16.5 / 18.7 | 1.96 s (n = 801) | 2376 / 2376 | pass, < 3.0% |
| 9 rounds, `--fast`, after the Kivy changes (task 26) | 99 / 9 / 0 | 365 | 1 | 0 | 99 | 15.8 / 20.9 | 2.19 s (n = 801) | 2376 / 2376 | pass, < 3.0% |
| 1 round, app latency on (no `--fast`) | 11 / 1 / 0 | 39 | 1 | 0 | 11 | 17.4 / 19.8 | 3.22 s (n = 89) | 264 / 264 | clean |

A step's time covers the whole action: one or two OCR reads (p95 124 ms over 4,622 reads), the
mouse or keys, any popups answered on the way, and the read-back. The survey's "p95 action under
2 s" holds only just, and only with `--fast`. Per step, search (p95 2.7 s: type, copy the value
back, wait for "Found at row"), export (2.4 s) and the Reports tab (2.4 s, which answers up to
two popups) are over 2 s; Home, Open and the other tabs are under 1.9 s. With the app's own
latency on (search takes 0.3 to 1.2 s), search's median is 2.9 s. Rows run at about 16 s against
3 to 10 s on the UIA builds: every check is a screen read, not a property read.

After the 9-round run, two fixes went into how the adapter builds a popup's text: lines in
top-to-bottom order, and nothing below the first wrapped line. Before them, one round-7 popup's
text read "2025-10-23 2025-04-27 No procedure found ...", picking up grid dates below the popup;
that row recovered on a retry. A 12-row round after the fixes (seed 23) was clean: 11 / 1 / 0,
0 mismatches, every popup's text its own.

### Java Swing: the Access Bridge, or OCR without it
Swing was task 3 of the follow-up survey. Swing draws every control itself inside one
`SunAwtFrame`, so UI Automation sees each top-level window as one opaque pane. Its message boxes
are JOptionPanes and Save As is a JFileChooser, all drawn by Java in their own `SunAwtDialog`
windows. The build ([swing/](swing/CardioSysSwing.java)) is one Java file, built with JDK 25 and
packaged by `jpackage` as an app image. `--no-jab` starts it with no assistive technology loaded,
whatever the per-user setting.

**New in winrpa: a Java Access Bridge client** ([R/jab.R](../R/jab.R), `src/jab_bridge.cpp`).
`rpa_jab_window()` returns the Java root of a window. `rpa_jab_tree()`, `rpa_jab_find()` and
`rpa_jab_wait_find()` search it by role, name and description. `rpa_jab_click()`,
`rpa_jab_set_text()`/`rpa_jab_get_text()`, `rpa_jab_select()` and
`rpa_jab_table_info()`/`rpa_jab_table_cell()` act on and read the controls. The bridge DLL is
loaded at run time from the installed JDK/JRE, so winrpa still has no build dependency. All
bridge calls run on one background thread with its own message loop, as the bridge requires.
`rpa_jab_click()` clicks with the mouse by default. A Swing button's accessible action runs
through `invokeAndWait`, so an action that opens a JOptionPane doesn't return until the dialog
closes.

The survey asks for two runs against this build, plus a check of the error message.

**(b) JAB on: S-pass.** The adapter ([R/swing.R](R/swing.R), `swing_jab_adapter`) reads and
acts only through the bridge: text fields by their label, tabs as `page tab`, the JOptionPane's
message from its labels, and the file name as the JFileChooser's only editable text field.
`swing-jab 9 --fast --chaos 0.3 --seed 21 --answer-no-once`: 99 / 9 / 0, 348 dialogs, 1 retried
step (the `--answer-no-once` No), 0 mismatches, 99 valid PDFs. Mean 3.5 s and max 6.7 s per row,
p95 step 0.61 s (n = 801). That is about as fast as the Win32 and Lazarus builds.

**(a) JAB off: F-pass over OCR.** The other adapter (`swing_adapter`) uses only what Windows
gives any app: window titles from UIA, `rpa_ocr()`, an image match for the icon-only Home
button, and the mouse and keyboard. Every action is checked by reading the screen again, or the
field's text over the clipboard. A failed check saves the window and the OCR text.
`swing 9 --fast --chaos 0.3 --seed 21 --answer-no-once`: 99 / 9 / 0, 355 dialogs, 1 retried
step, 0 mismatches, 99 valid PDFs. Mean 11.7 s and max 14.6 s per row, p95 step 1.49 s
(n = 801; Open 1.64 s, search 1.73 s), OCR p95 307 ms over 3,373 reads. Label words read:
2178 / 2376. The only label missed was "Export PDF", read as `Export POF` in all 99 rows, so the
Reports page is proved by "Report status" and the export click uses `Export P[DO0]F`.

**X: the bridge off and the JAB adapter.** `swing-jab-off` starts the app with `--no-jab`, then
runs the JAB adapter. The run stops at login with: *"This is a Java window (SunAwtFrame), but the
Java Access Bridge is not serving it. The bridge is enabled for this user now; restart the app so
it loads it."* The whole run, including the launch, took 9 s. When the per-user switch is off,
the message says to run `jabswitch -enable` instead. These runs used the per-user setting as it
was; the tests never run jabswitch.

**What Windows OCR gets wrong on Swing's 12 px font.**
- *Scale.* At the default scale 2, OCR drops short words (MRN, GTN, Missing) and reads
  "Medication 1" as "Medication I". Scale 4 reads every label except "Export PDF", but loses
  "65 %" on the Haemodynamics page, which scales 2 and 3 both read. The adapter reads at scale
  4, and looks for a missed value again at 2 and 3 before failing.
- *Characters.* "OK" reads as `0K`.
- *Focus ring.* A focused tab or button carries a focus-ring glyph inside the word or line:
  `Repor•ts`, `Yes • No`. Both buttons of a JOptionPane come back on one OCR line, so a
  whole-line pattern like `^Yes$` never matches. Buttons are matched as whole words instead.
- *Painting.* A JOptionPane captured before Java paints it shows whatever is behind it. One run
  stopped on an "unknown dialog" whose text was a file list from the desktop. The caption is
  drawn by Windows, so a capture without "CardioSys" in it is treated as not painted yet.
- *Small buttons.* OCR often misses the small Open button, so the adapter double-clicks the found
  row, found by its procedure number.

**Two runner bugs the first 9-round F-pass found.** It ended 37 / 4 / 67. Both bugs were in the
OCR adapter, not winrpa.
- *A late answer.* A "No procedure found for CP-2026-9999" popup was decided before its button
  had painted, so the click never happened. It was answered during the next row's search, which
  marked CP-2026-0001 as not found. That was a silent wrong outcome. The adapter now decides only
  once it can see the button. `cis_choose()` also counts a "No procedure found" message only if
  it names the current row.
- *A modal left open.* In round 4 the JFileChooser's file name read back empty over the
  clipboard. The row failed as it should, but the dialog stayed open, modal over the main window,
  and every later row failed behind it. The adapter now closes a leftover Save dialog before
  search and Home. The read-back now copies up to three times and retypes once before giving up.

### WPF with 20,000 rows: virtualization, stale elements, and reading it all
Task 4 of the follow-up survey. The WPF build gained `--rows N`: the home view becomes a
worklist `DataGrid` with N rows (synthetic filler `CP-2025-nnnnn` plus the 30 real procedures,
the first at row 7,342), row virtualization on, `VirtualizationMode=Recycling`. Variants:
`--standard` uses WPF's default non-recycling mode, `--group` groups by cardiologist with
`IsVirtualizingWhenGrouping`, `--no-virtualize` is the control, and `--row-names` names rows after
the procedure number. Without it a row is named after its .NET type, "CardioSysWpf.ProcRow", as
in most WPF apps. Search reports "Found at row N. Select it, then Open." but neither selects nor
scrolls, so the robot has to reach the row and click it. A click on the wrong row shows up as
"Selected <other proc>." in the status bar.

**What UIA sees.** GridPattern reports 20,000 rows; about 19 DataItems exist in the tree. A search
by name finds nothing until the row is on screen. `GridPattern.GetItem(r, c)` makes the grid
scroll row r into view and returns the cell (0.03 s for row 7,342). A cell held from before a
scroll goes dead rather than being reused: its name turns into "Item: CardioSysWpf.ProcRow,
Column Display Index: 0" with an empty rectangle. WPF peers belong to the item, not the
recycled container, so the held element never names another row. TablePattern returns no
column headers; the HeaderItem children carry them. Two more traps:
- UIA answers `GridItem.Row` and `GridItem.Column` with 0 for an element that has no GridItem
  pattern, so header text blocks and column-resize thumbs look like cell (0, 0).
- A row realised by `FindItemByProperty` and `Realize` has an empty rectangle and no cells for
  about 0.1 s. Its cells can keep the placeholder name for up to 0.5 s.

**New in winrpa**
- `rpa_find_item(container, value, property)`: ItemContainerPattern `FindItemByProperty`, then
  `VirtualizedItem.Realize` and `ScrollItem.ScrollIntoView`. It reaches rows that are off screen,
  then waits (`settle`, 2 s at most) until the row has been laid out. Its `how` attribute says
  what it did.
- `rpa_click(expect_name =)`: after scrolling the element into view, its name is read again. If
  it is not `expect_name`, the click is refused with a `winrpa_stale_element` error.
- `rpa_read_table()` reads every row GridPattern reports, not the visible slice. It asks
  `GetItem` for the row a page below the first missing one (the grid scrolls that page into view),
  waits for that row's rectangle to hold still, then reads the rows and their cells in one cached
  call (children of the grid, then children of each row) and repeats. Only elements with the
  GridItem pattern count as cells; rows, group items and headers never do. A cell a recycled row
  still reports with no rectangle is skipped, and an empty value never replaces text already
  read. If a row cannot be read it stops with an error. The scroll position is put back
  afterwards. `rows =` reads a range; the `ms` attribute splits time between `GetItem` and the
  batched reads. `rpa_grid_info()` also falls back to HeaderItems.

**Reading 20,000 rows.** Three designs were timed on the recycling grid:

| Read | Rows 7000–7400 | All 20,000 | Note |
|---|---|---|---|
| one `GetItem` per cell | | about 7.5 min (estimate, 3.75 ms a cell) | |
| `GetItem` on the first missing row, then a cached descendants search | 23.8 s | stopped at row 7,713 | each page was 1 new row; the run ended with "GetItem returned no cell" |
| `GetItem` a page ahead, cached descendants search | 5.0 s | 372 s | correct, but the descendants search also walked each cell's text element |
| `GetItem` a page ahead, cached children of grid and rows (shipped) | 5.6 s | 194–197 s | 1,886–1,898 batch reads, 0 single cells, 0 duplicates, 0 empty cells |

Almost all the time is WPF realising rows: about 10 ms a row. The shipped read on each variant:

| Variant | Rows 7000–7400 | All 20,000 | Result |
|---|---|---|---|
| recycling | 5.6 s | 194–197 s | correct |
| standard (non-recycling) | 10.8 s | 332 s, 1,147 batch reads | correct, 0 duplicates, 0 empty, 30 CP-2026 rows |
| grouped by cardiologist | 8.4 s | 239 s, 1,156 batch reads | correct |
| no virtualization | 1,413 s | not run (hours) | correct for the range |

The first grouped read took 1,707 s and was wrong: 1 duplicate, 31 CP-2026 rows, and row 7,342
held another procedure. Recycled containers had overwritten good values with placeholders, and
header text blocks had been read as cell (0, 0). Walking into the headers also tripled the batch
reads. In standard mode a batch read straight after `GetItem` found only a few rows laid out (75
ms a row); waiting for the realised row's rectangle to hold still brought it to about 17 ms.

**No virtualization is the slow case, not the easy one.** The app takes 90 s to start and holds
5.5 GB. WPF finds each next row by listing all 20,000 of them, so a walk of the grid grows with
the square of the row count. `rpa_find_all(grid, control_type = "DataItem")` times out after 66 s
(UIA's transaction timeout, `0x80131505`; the error now says so). `rpa_read_table()` raises that
timeout to 2 minutes for its own calls; when the walk still times out it reads cell by cell. Rows
7000–7400 took 1,413 s, measured with a 10-minute limit, so up to 10 of those minutes were the
walk that timed out. `rpa_find_item()` (0.4 s) and `rpa_grid_cell()` (0.7 s) stay quick, so that build's
adapter opens rows through those and skips the full read.

**S-pass, 9 rounds each** (`--fast --chaos 0.2 --seed 11`; round 5 sorts the grid by
Cardiologist, which moves every row; every round starts with a held-element probe):

| App | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Verdict |
|---|---|---|---|---|---|---|---|
| wpf-20k | 99 / 9 / 0 | 320 | 0 | 0 | 99 | 9.3 / 10.4 | pass |
| wpf-20k-typenames | 99 / 9 / 0 | 320 | 0 | 0 | 99 | 9.4 / 11.3 | pass |
| wpf-20k-group | 99 / 9 / 0 | 320 | 0 | 0 | 99 | 13.1 / 18.6 | pass |
| wpf-20k-novirt | 99 / 9 / 0 | 322 | 3 | 0 | 99 | 47.2 / 604.5 | pass |

Logins took 146.0 s, 149.0 s, 246.8 s and 163.5 s: the app builds its 20,000 rows before the
sign-in window answers. On wpf-20k, `rpa_read_table()` read all 20,000 rows in 144 s at the
end of the run.

The adapter ([R/wpf.R](R/wpf.R), `wpf20k_adapter`) opens a row by `rpa_find_item` where rows
carry the procedure number. For type-named rows, and for the no-virtualization build, it uses
`rpa_grid_cell(grid, N, 1)` with N from the status text, then checks the cell's name. Both
routes click with `expect_name` and then require "Selected <proc>." in the status bar. The
probe holds the top visible cell (on the no-virtualization build, cell (1, 1)), scrolls to row
15,000 or 20, and clicks the held element again: winrpa scrolls it back into view, reads its
name, and clicks it only if it still names the same row.

The first S-pass round found two problems in the test app and harness rather than winrpa. Row 1
started out selected: an explicit `ListCollectionView` as `ItemsSource` syncs the current item,
so clicking row 1 changed nothing and the round-1 probe saw "no selection". The app now sets
`IsSynchronizedWithCurrentItem = false`. On the recycling build 59 of 108 opens needed a retry,
because the row had been realised but not yet laid out; `rpa_find_item()` now waits for that.

**With a record open, the no-virtualization window stops answering.** The first 9-round run on
that build failed its first search three times, at about 2 minutes an attempt. The adapter's
searches for the overlay, the Open button and the absent Summary tab had no depth limit. UIA's
`FindFirst` searches depth-first, so a search for anything that comes after the grid in tree order,
or for something that is not there, walks all of the grid's ~140,000 elements. The window's panels
have no automation peers, so these controls are children of the window (the tabs one level down),
and `max_depth = 1` or `2` fixed the home view. The record view stayed stuck: the Open check
failed twice, at 4–5 minutes an attempt, while the screenshot showed the record open. With a
record open, the home view is Collapsed but still holds its 20,000 realised rows, and WPF then
took 65 s to list the window's children. On Home the same depth-1 walk takes 0.0 s. A bounded
search of the window took 183–196 s and found nothing, and managed UIA's `FindAll(Children)` hit
the timeout. Every search scoped to the window lists those children first. In the same state,
`ElementFromPoint` stayed instant, and so did walking up from the hit and listing the tab
control's children.

So winrpa gained `rpa_element_at(x, y, control_type =)`: the element at a screen point, or its
nearest ancestor of a given type, found by a hit test and a walk up the parents, never by listing
a container. With `points = TRUE` the adapter finds the status bar, the toolbar and the Actions
menu once on Home and holds them. It finds the tab control from the window's centre: in record
view that point lies in the open tab page, whose ancestors are its TabItem and the Tab, and on
Home it lies in the worklist, which has no Tab above it. With the overlay up, the hit at the
centre is either its text or the window itself (the card and the dimmed backdrop have no peers),
so only then does the adapter scan a column of points for the text, then the row below it for the
Yes and No buttons. The UIA timeout error now points to `rpa_element_at()` too.

The next 9-round run stalled in the runner, not the adapter. The trial's PDFs were still in the
output folder, so the export asked "... already exists. Do you want to replace it?". The runner
looked for that prompt with `rpa_find_all()` from the desktop root, and that search descends into
the app window. It never found the prompt in time, and row 1 failed after 19 minutes. The runner
now reaches the prompt by its window: `rpa_window()` returns the top owned window, and a hit test
at each dialog's centre covers the case where it does not. A 3-row trial then answered all three
replace prompts.

The run after that failed once, in round 5, where the worklist is sorted by Cardiologist. The
sort found the column header by listing the grid's children, which on this build are the 20,000
realised rows, so UIA timed out (491 s). In points mode the adapter now takes the grid from the
point at the window's centre, and finds the header by hit tests along the grid's top edge. After
the sort, the unvirtualized grid re-lays out every row: `GetItem` returned no cell for 85.6 s, so
the sort step waits until cell (1, 1) comes back with its text.

The fourth run passed. The sort row (round 5, CP-2026-0001) took 604.5 s, which includes the
93 s wait for the grid. The probe straight after the sort raised an error rather than a wrong
click: the held cell (1, 1), CP-2026-0030 after the sort, was clicked, but the status bar kept
"No match." from the last search and the row was not selected. The other 8 probes clicked the
right row. On the grouped build 1 of 9 probes also raised an error: `rpa_click()` refused the
click because another window covered the point (item 9 below). No probe on any build clicked a
wrong row.

### MSHTML: Internet Explorer's engine in a WinForms host and in an HTA
MSHTML (Trident) was task 6. Internet Explorer is gone from Windows 11, but its engine is still
there and still runs line-of-business apps: WinForms and VB6 programs built on the WebBrowser
control, and HTML Applications run by `mshta.exe`. One page ([mshtml/page/](mshtml/page/app.js),
ES5 only) runs in two hosts:

- **MSHTML** ([mshtml/winforms/](mshtml/winforms/Program.cs)) is a .NET Framework 4.8 WinForms
  window around the WebBrowser control. The host gives the page `window.external` for login, data
  and the event log, plus its own MessageBox and SaveFileDialog.
- **HTA** ([cardiosys.hta](mshtml/page/cardiosys.hta)) is the same page under `mshta.exe`, with no
  program of its own. `hta.js` does the host's work over ActiveX. "Save report as" is a dialog
  inside the page with a path box, because an HTA has no file dialog. Replacing a file asks with
  `confirm()`.

What UIA sees is close to WebView2. The page is an `Internet Explorer_Server` pane, and DOM ids
come through as AutomationIds, so `#user`, `#proc-input` and `#open-btn` work as selectors. Result
cells are DataItems named by their text, and `role="tab"` buttons are TabItems. Elements with the
`hidden` attribute drop out of the tree, so "is it shown" is just "can it be found".

There are three kinds of dialog:
- `alert()` and `confirm()` are ordinary `#32770` boxes ("Message from webpage" in the WinForms
  host, the window title in the HTA) with a Static text and OK/Cancel. The runner answers them like
  any native box.
- `confirm()` has no No button, so the runner now maps a No answer to Cancel.
- The in-page "Unsigned report" modal (`role="dialog"`) is answered through its buttons.

The adapter ([R/mshtml.R](R/mshtml.R)) is about 130 lines, and the two hosts differ only in
`save_as`. Neither needed a change in winrpa.

| App | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Verdict |
|---|---|---|---|---|---|---|---|
| MSHTML (WebBrowser in WinForms, .NET 4.8) | 99 / 9 / 0 | 312 | 1 | 0 | 99 | 4.5 / 5.9 | pass, < 3.0% |
| HTA (`mshta.exe`) | 99 / 9 / 0 | 311 | 1 | 0 | 99 | 3.7 / 4.7 | pass, < 3.0% |

Both runs used `9 --direct --fast --chaos 0.2 --seed 11 --answer-no-once`. The one retried step
in each is the planned No (here Cancel) to the first "Record not filled" warning. Each run
answered 27 in-page modals, about 100 session warnings, and 89 "already exists" prompts.

**One build trap: an HTA must not ask for IE=edge.** With `X-UA-Compatible: IE=edge`, the first
HTA launch stopped on a "Script Error" box: "Unable to get property 'match' of undefined or null
reference". From IE10 mode on, `mshta` ignores the `<hta:application>` element, so
`cisapp.commandLine` was undefined. The page now asks for `IE=9`, as HTAs in the wild usually do.
The modal also centres with `margin: auto`, because IE9 mode has no flexbox. The WinForms host is
not affected: its page, `index.html`, keeps `IE=edge`, which selects IE11 mode without any registry
setting.

### PySide6: Qt Widgets, Qt Quick and Qt WebEngine from Python
Qt for Python was task 7. Three apps in [pyside/](pyside/) share one data layer
([cis_data.py](pyside/cis_data.py)), and switches pick the variants:

- **Widgets** ([cardiosys_qtwidgets.py](pyside/cardiosys_qtwidgets.py)) is the Qt C++ build again,
  written in Python. `--no-names` clears every `objectName`; `--qt-dialog` uses Qt's own
  QFileDialog instead of the shell's Save As.
- **Qt Quick** ([cardiosys_qml.py](pyside/cardiosys_qml.py), [qml/](pyside/qml/CisApp.qml)) is one
  QML scene. Its widgets come from a small kit in two versions: Qt Quick Controls, or bare
  `Rectangle` + `MouseArea` items (`--bare`). `--no-a11y` leaves out every `Accessible.*`
  property, `--no-names` every `objectName`, and `--window-root` swaps the `ApplicationWindow`
  root for a plain `Window`.
- **WebEngine** ([cardiosys_qtweb.py](pyside/cardiosys_qtweb.py)) is the Electron page in a
  QWebEngineView, with a Python bridge over QWebChannel. `--cdp-port` sets
  `QTWEBENGINE_REMOTE_DEBUGGING` before Qt starts.

What UIA sees:

- **Widgets with no names.** AutomationIds become class chains
  (`QApplication.QMainWindow.QStackedWidget.QWidget.QLineEdit`). Every control can still be found
  by its name: the line edit takes its name from its buddy label. The one exception is Home, an
  icon-only tool button with neither name nor id: it is the left-most button on the tool bar.
  `qt_adapter(ids = FALSE)` does this.
- **Qt Quick.** Controls have names from their text, so buttons, tabs and menu items are found by
  name with or without `Accessible.name`. An item with no `objectName` adds its QML type to the id
  chain (`KHomeButton_QMLTYPE_19`). The number depends on load order, so match the type name and
  never the number. Result cells are ListItems in the Controls kit and DataItems in the bare kit.
  The message box is a Window holding a Text with the message. Qt Quick's FileDialog is the shell
  dialog, so the shared Save As code works unchanged.
- **Bare Qt Quick is in the tree only through `Accessible.*`.** With the property, a Rectangle
  button is a Button, a cell a DataItem, and the page is as easy as the Controls one. Without it,
  UIA shows the window, its title bar and one empty Group, nothing else. A Text is no different:
  the bare kit's labels needed `Accessible.role: StaticText` before the tab checks could see them.
  A `objectName` on a field's wrapper Rectangle is lost too, because the wrapper is not in the
  tree; only its TextInput child is.
- **The root makes no difference** to automation: `Window` and `ApplicationWindow` give the same
  tree below the content item.
- **WebEngine** bridges Chromium's tree itself. The page is a Document, and AutomationIds are Qt
  chains ending in the DOM id (`…QWebEngineView.QObject.view-login.QObject.user`). One element
  lost its id: `#proc-input` comes through with no id at all, and is found by its label
  "Procedure no.". `webview2_uia_adapter(host = "qt")` handles the chain and the label.
  Over CDP, the Electron adapter worked as it is.

The bare build without `Accessible.*` is driven like Dear PyGui, from the screen
(`pyside_qml_ocr_adapter()` in [R/pyside.R](R/pyside.R)). OCR finds the labels; the fields and
the icon-only Home button are clicked at the layout's offsets, scaled by the window's DPI; each
field is read back with Ctrl+A, Ctrl+C. The message box text is read from the dimmed page. Save As
is still the shell dialog.

| App | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Verdict |
|---|---|---|---|---|---|---|---|
| Widgets | 99 / 9 / 0 | 308 | 0 | 0 | 99 | 3.2 / 4.3 | pass, < 3.0% |
| Widgets, no objectNames | 99 / 9 / 0 | 308 | 0 | 0 | 99 | 3.0 / 4.0 | pass, < 3.0% |
| Widgets, QFileDialog | 99 / 9 / 0 | 308 | 0 | 0 | 99 | 2.3 / 2.9 | pass, < 3.0% |
| Qt Quick Controls | 99 / 9 / 0 | 315 | 0 | 0 | 99 | 3.9 / 7.1 | pass, < 3.0% |
| Qt Quick Controls, `Window` root | 99 / 9 / 0 | 315 | 0 | 0 | 99 | 4.9 / 9.5 | pass, < 3.0% |
| Qt Quick Controls, no Accessible, no objectNames | 99 / 9 / 0 | 315 | 0 | 0 | 99 | 8.0 / 10.0 | pass, < 3.0% |
| Qt Quick bare, with Accessible | 99 / 9 / 0 | 315 | 0 | 0 | 99 | 6.8 / 9.2 | pass, < 3.0% |
| Qt Quick bare, no Accessible (OCR) | 99 / 9 / 0 | 308 | 0 | 0 | 99 | 10.7 / 14.7 | F-pass, < 3.0% |
| WebEngine over CDP | 99 / 9 / 0 | 308 | 0 | 0 | 99 | 3.9 / 8.1 | pass, < 3.0% |
| WebEngine over UIA only | 99 / 9 / 0 | 308 | 0 | 0 | 99 | 5.6 / 7.5 | pass, < 3.0% |

The dialog counts differ by 7 only because the QML output folders already held all 11 PDFs, so
every save there asked "already exists".

Read the times as rough. The same Qt Quick Controls build with the same seed took between 4.0 and
9.9 s per row in short runs on the same day, so these rows do not rank the variants by speed.

All runs used `9 --direct --fast --chaos 0.2 --seed 11`. The OCR run read the window 4,451 times
(p95 90 ms) and found every label it checked (2,178 of 2,178 words); the p95 step took 2.45 s.
No step failed, so the F-pass rule of a screenshot and OCR dump per failure was never needed.

**One winrpa fix: `rpa_type()` now checks that SetValue took.** On WebEngine's bridged Edit,
ValuePattern.SetValue returns success and changes nothing. The field stayed empty, the search ran
on "", and the step failed. In auto mode `rpa_type()` now reads the value back after SetValue; if
it doesn't match, it focuses the control, selects all and types the text (fix 20 below).

**One runner fix.** Builds that share an event log (the three Widgets variants) ran back to back,
and the last save of one run fell inside the 2-second slack of the next run's log window. That
showed as one log mismatch. The cross-check now starts at the app's own "start" event.

**Two traps in Qt Quick Controls, both about popups.**
- **Popups scale in.** A Menu and a Dialog both grow from a point. A click on "Export PDF..." sent
  as soon as the item appeared landed beside it, and the menu stayed open. The adapter now waits
  until the item's rectangle holds still before clicking.
- **The app reuses one message box.** A Yes to "Record not filled" or "Unsigned report" can open
  the session warning at once in the same box, within the same frame, so the box is never seen
  closed. The first 9-round runs of the four UIA-driven QML builds failed on this: the adapter
  waited for the box to close, timed out, and retried the step. In each build four exports failed and
  16 more tab steps needed a retry. The adapter now counts a dialog as answered when the box
  closes *or* shows a different text. If neither happens, the click missed, and the next poll
  answers it again. A single-round run at chaos 0.7 (61 dialogs) was then clean, and the four
  builds were run again for 9 rounds (rows above).

**A second runner fix: a retry could act on a step that was already finished.** This is why those
four exports failed instead of recovering. Attempt 2 began by answering the session warning left
over from attempt 1, and the app went on to open Save As by itself. The runner then clicked
Actions behind that modal dialog and timed out, twice. After answering a leftover dialog on a
retry, `cis_step()` now first checks whether the step is done, and acts only if it is not. The
change was made after the runs above. It affects retries only, and those runs had none.

### Win32 list of 50,000 rows, and ActiveX hosts in ATL and WinForms
Task 8 has two parts: a classic ListView too large to walk, and programs whose window holds
another vendor's ActiveX control.

**The list.** The Win32 build takes `--rows 50000` and then shows its worklist in an owner-data
("virtual") `SysListView32`: the control stores no text and asks the app for each cell. There are
three variants: 64-bit; 32-bit and not DPI-aware, driven from 64-bit R; and `--drawn`, where the app
paints every cell itself and gives the control no text. winrpa's new `rpa_listview_*()` functions ask
the control with `LVM_*` messages, passing the structures through memory allocated in the app.

| Working on 50,000 rows (64-bit app) | Time |
|---|---|
| Read every row and 7 columns, `rpa_listview_read()` | 5.4 to 6.8 s (32-bit app: 7.4 to 8.7 s) |
| Find a row by its first column, `rpa_listview_find()` | 1 ms (p95) where the app answers `LVN_ODFINDITEM`; about 0.7 s by scanning |
| Find a row by name over UIA, `rpa_find()` | 8.5 s |
| List the rows over UIA, `rpa_find_all(control_type = "ListItem")` | 59 s, for the first 100 |
| Find a control that comes *after* the list over UIA | 42 to 45 s; 0.01 s with `max_depth = 1` |

- **Any UIA search that passes the list pays for all of it**, even a search for a button. The
  adapter ([R/win32.R](R/win32.R)) looks for controls among the window's direct children only. In
  the 32-bit app an unbounded search ran into UIA's timeout after 66 s.
- **Row numbers go stale.** `rpa_listview_select(expect =)` reads the first column again and
  refuses a row that no longer holds it. Each run asked for the wrong row once per record: 99 of 99
  refused, none selected.
- **Painted cells read as empty.** `rpa_listview_read()` warns (`winrpa_listview_blank`) instead of
  passing off 50,000 blank rows as data. The adapter selects the row, takes its rectangle from the
  control and reads it by OCR. OCR scale mattered: of 30 captured rows, 1.5x read all 30, 2x read
  28, 2.5x read 2, and 3x or 4x none. The adapter reads at 2x, and again at 1.5x if the record's
  identifiers don't match.

**The ActiveX hosts.**
- **ATL** ([atl/](atl/main.cpp)) is a C++ frame whose `CAxWindow` hosts `Shell.Explorer`, showing the
  MSHTML page above. The host talks to the page through a hand-written `IDispatch`. UIA sees an
  `AtlAxWin140` pane and the same page elements below it as in the WinForms host, so the MSHTML adapter
  drove it unchanged.
- **AxHost** ([axhost/](axhost/Angiogram.cs)) is the .NET 4.8 WinForms build, 32-bit, with a sixth tab
  holding the Windows Media Player control through an AxImp wrapper. The runner opens that tab for
  every record and plays a short synthetic angiogram.

**UIA stops at the media player's edge.** It shows one pane with no children and no patterns. The
control does describe its buttons, but only through MSAA's *window* object (`OBJID_WINDOW`): asked
for its *client* object, which is the one UIA's bridge uses, it reports no children. The pane's name
is wrong as well: WinForms names a control after the label before it, so the player is called
"Signed". winrpa does not read `OBJID_WINDOW`. The adapter ([R/winforms.R](R/winforms.R)) finds the pane
by its class, checks that the point where Play should be belongs to it, clicks, and reads the
player's status line by OCR until it says "Playing". The app logs the control's own
`PlayStateChange` event as an independent check: 99 plays by the runner, 99 in the log, for the
same records.

| Build | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Verdict |
|---|---|---|---|---|---|---|---|
| Win32, 50,000 rows, 64-bit | 99 / 9 / 0 | 310 | 0 | 0 | 99 | 4.2 / 5.0 | pass, < 3.0% |
| Win32, 50,000 rows, 32-bit | 99 / 9 / 0 | 310 | 0 | 0 | 99 | 4.7 / 6.1 | pass, < 3.0% |
| Win32, 50,000 painted rows (OCR) | 99 / 9 / 0 | 310 | 0 | 0 | 99 | 4.0 / 6.5 | pass, < 3.0% |
| ATL `CAxWindow` with MSHTML | 99 / 9 / 0 | 310 | 0 | 0 | 99 | 4.6 / 9.3 | pass, < 3.0% |
| WinForms AxHost with Media Player | 99 / 9 / 0 | 335 | 0 | 0 | 99 | 6.6 / 12.9 | pass, < 3.0% |

All runs used `9 --direct --fast --chaos 0.2 --seed 11`. On the painted list OCR read 594 of 594
cells. The first ATL run stopped at login, before its first record: another program's window was in
front, and winrpa refused to click into it (fix 9 below). The row above is the rerun.

The Win32 and WinForms sources changed for these builds (shared code moved to
[win32/core.h](win32/core.h); the extra tab), so the plain builds were run again for one round: 11 ok
and 1 not found each, no retries or mismatches. So was Dear PyGui, because fix 22 changes what OCR
is given: the same result, 264 of 264 label words.

**Building them.** `win32\build_msvc.cmd` and `atl\build.cmd` need Visual Studio 2026 with ATL;
`axhost\build.cmd` needs the .NET SDK and AxImp from the Windows SDK. The Win32 sources were
missing from the repository until now: an ignore rule meant for Delphi's `Win32/` output also
matched `win32/` on Windows.

### Mixed hosting: WinForms inside WPF, and WPF inside WinForms
Task 9 puts one UI framework inside the other, where the two meet at a child window.
- **WPF host** ([mixed/wpfhost/](mixed/wpfhost/HostedWorklist.cs)) is the WPF build with its
  worklist replaced by a `WindowsFormsHost`. Inside it are a WinForms ComboBox (cardiologist), a
  DateTimePicker (from date) and a 1,000-row DataGridView.
- **WinForms host** ([mixed/formshost/](mixed/formshost/HostedWorklist.cs)) is the WinForms build
  with its worklist replaced by an `ElementHost`. Inside it are a WPF ToggleButton that opens a WPF
  `Popup` listing the cardiologists, and a virtualizing WPF DataGrid with all 10,000 rows.

Each is built for .NET 10 and for .NET Framework 4.8. In both, the filters decide which rows the
grid shows, and Search only reports the row: "Found at row 412 of 431. Select it, then Open."

**What the runner does** ([R/mixed.R](R/mixed.R)). It crosses each seam by keyboard and checks every
landing with the new `rpa_focused()`:
- WPF host: procedure box, then Tab to Search, then Tab into the hosted ComboBox (WPF to WinForms)
  and Tab to the date.
- WinForms host: Tab from Search to the date, then Tab into the hosted filter (WinForms to WPF),
  and after the choice Shift+Tab back out (WPF to WinForms).
- It picks the cardiologist from the opened list.
- In the WPF host it types the date part by part and opens the calendar drop-down every third
  search.
- It fetches the found row's cell with `rpa_grid_cell()`, checks it holds the procedure number,
  scrolls it into view and clicks it. In the WPF host it then Tabs from the grid to Open (WinForms
  to WPF) and presses Space.

The app logs the filters it applied with every search. Across the four runs below all 432 searches
were logged (108 each, one per click on Search) with the procedure's own cardiologist. Every from
date fell on, or up to 40 days before, the procedure's date.

**What the seam did and didn't do**
- **Tab crossed cleanly every time**, both ways, on both runtimes: 207 crossings per WPF-host run
  and 216 per WinForms-host run, with the focus where expected each time.
- **The trees join up.** UIA shows the hosted controls under the host's pane, so each is found by
  `max_depth = 1` steps from the window. The WPF popup and the WinForms calendar are separate
  top-level windows, and items in the popup are still found from the main window.
- **The hosted DataGridView is a WinForms grid with the same problems.** The 4.8 build died on
  `GetItem` (StackOverflowException), and over UIA `rpa_read_table()` on the .NET 10 build had not
  read 1,000 rows after 400 s. winrpa now reads WinForms grids through MSAA (fix 27): 1.6 s on
  .NET 10 and 2.7 s on 4.8, with `rpa_grid_cell()` in 0.004 s and 0.1 s.
- **The DateTimePicker accepts a ValuePattern write and ignores it.** `rpa_set_value()` returned
  success and the date stayed at 2025-01-01 on both runtimes. winrpa now warns when a control's
  value doesn't change (fix 28).
- **Typing the date needs care.** The control keeps the part edited last selected, and Left and
  Right wrap around. The first trial typed the second search's year into the day. The runner now
  clicks the year before typing, then reads the date back.
- **The WPF grid scrolls itself.** The cell `rpa_grid_cell()` returns from the WPF DataGrid is
  already in view. Rows in the WinForms grid were scrolled in through MSAA `accSelect` (99 of 99).

| Build | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Verdict |
|---|---|---|---|---|---|---|---|
| WPF host, .NET 10 | 99 / 9 / 0 | 309 | 0 | 0 | 99 | 5.5 / 7.1 | pass, < 3.0% |
| WPF host, .NET 4.8 | 99 / 9 / 0 | 309 | 0 | 0 | 99 | 5.9 / 8.7 | pass, < 3.0% |
| WinForms host, .NET 10 | 99 / 9 / 0 | 309 | 0 | 0 | 99 | 5.7 / 7.5 | pass, < 3.0% |
| WinForms host, .NET 4.8 | 99 / 9 / 0 | 309 | 0 | 0 | 99 | 5.8 / 7.5 | pass, < 3.0% |

All runs used `9 --direct --fast --chaos 0.2 --seed 11`. The plain WinForms build (.NET 4.8) shares its source with the WinForms host, so it was run again for one round: 11 ok and 1 not found, no retries or mismatches.

**Not tested: a per-monitor DPI mismatch.** This PC has one display at 100% scale, so a DPI-aware
and a DPI-unaware build look the same. Testing it needs a second display or a change to the display
scale.

**Building them.** `mixed\build.cmd` needs the .NET 10 SDK and the .NET Framework 4.8 targeting
pack. The WPF and WinForms sources are shared with the plain builds (`#if WFHOST`, `#if WPFHOST`).

### Flutter: a drawn UI whose tree is there at once
Task 10 is CardioSys in Flutter 3.47 for Windows ([flutter/lib/main.dart](flutter/lib/main.dart)).
Everything is drawn by Flutter into one `FLUTTERVIEW` child window:
- Sign-in, splash and the main screen share one window, which the runner retitles.
- Every prompt is a `showDialog` drawn in the canvas.
- The Haemodynamics tab has an ECG strip drawn with `CustomPaint`.

Save As is the Windows shell dialog. The C++ runner opens it over a method channel
([flutter_window.cpp](flutter/windows/runner/flutter_window.cpp)), and the PDF is written by hand,
so the app needs no package from pub.dev and builds offline. The `flutter-noids` build (`--no-ids`)
drops every `Semantics(identifier:)` and the tooltips on the icon-only toolbar buttons, so Home
has no name.

**What UIA sees, against what the research report expected.** The report expected these things,
from older Flutter releases:
- a tree reached only through MSAA/IAccessibleEx;
- an empty first walk that has to be woken;
- no Invoke, so DoDefaultAction would be needed.

None of that holds in 3.47:
- **The tree is there at once.** The sign-in fields are in the tree 10–12 ms after the first
  query on the window, in every run. The window itself takes about 1.2 s to appear, because Flutter
  shows it only after the first frame.
- **Buttons carry Invoke**, and the Edits take a value. `rpa_type()` and `rpa_click()` work
  unchanged.
- **`Semantics(identifier:)` never reaches UIA.** Every AutomationId is empty in both builds, so
  the identifiers changed nothing, and controls are found by name, type and place.
- **Roles are coarse.**
  - Tabs are Text named "Haemodynamics\nTab 3 of 5" with no pattern at all.
  - The File and Actions menu buttons and the DataTable cells are Text too.
  - These are clicked with the mouse. Popup menu entries and dialog buttons are Buttons with
    Invoke.
- **In-canvas dialogs need no special path.** While a dialog is up, the modal barrier takes the
  page below out of the tree. A known prompt Text plus Yes/No/OK Buttons is therefore the dialog,
  and the runner answers it with Invoke even while it is still scaling in.
- **`MergeSemantics` folds a container into one node.** Wrapping the Reports list in it turned
  three documents into a single Button whose name was all three titles, so the app now wraps
  only leaf controls.
- **The `CustomPaint` strip is not in the tree at all.** Reading it would need OCR or pixels.
- **An `onDoubleTap` on a DataTable cell delays the single tap.** The row was not selected yet
  when the runner pressed Open, so the app no longer sets `onDoubleTap`.

**The runner** ([R/flutter.R](R/flutter.R)):
- It finds tabs by the regex `^Name\n` and the grid cell by its exact text, and clicks both with
  the mouse.
- It clicks the Actions Text, then invokes "Export PDF..." once it holds still.
- In `flutter-noids` it takes the leftmost unnamed Button as Home.

| Build | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Verdict |
|---|---|---|---|---|---|---|---|
| Flutter (`flutter`) | 99 / 9 / 0 | 304 | 0 | 0 | 99 | 4.7 / 5.9 | pass, < 3.0% 
| Flutter, no identifiers or tooltips (`flutter-noids`) | 99 / 9 / 0 | 299 | 0 | 0 | 99 | 5.5 / 46.5 | pass, < 3.0% |

All runs used `9 --direct --fast --chaos 0.2 --seed 11`.

Two `flutter-noids` rows took about 46 s instead of 5 s:
- In both, the shell Save As took about 21 s to appear. The save then took about 21 s more, with
  nothing in the app's log in between.
- The other 97 exports took about 0.9 s, and the `flutter` build had none of these.
- Each stall is close to UIA's 20 s default time limit for a call to an app that isn't
  answering. That points to a provider that was briefly busy, most likely the shell dialog.
- The cause was not found. Neither step was retried, and both PDFs are valid.

**Building it.** `flutter build windows --release` in `stress/flutter`, with the Flutter SDK and
Visual Studio's C++ tools. The exe lands in `build\windows\x64\runner\Release`.

### wxPython, Tkinter on Tk 8.6 and 9.0, and CustomTkinter
Task 11 is CardioSys three more times in Python:
- **wxPython** 4.3 (wxWidgets 3.3) ([wx/cardiosys_wx.py](wx/cardiosys_wx.py)). Results go in a
  native `wx.ListCtrl`, or with `--grid` in a `wx.grid.Grid`, which wxWidgets draws itself.
- **Tkinter** with ttk widgets ([tk/cardiosys_tk.py](tk/cardiosys_tk.py)). The same script ran
  under Python 3.12 with Tk 8.6.15 (`tk86`) and under Python 3.14 with Tk 9.0.4 (`tk90`).
- **CustomTkinter** 6.0 ([tk/cardiosys_ctk.py](tk/cardiosys_ctk.py)). Every widget is drawn on
  a Tk canvas, warnings are drawn popups, and the entries show grey placeholders instead of
  labels.

Prompts are `wx.MessageDialog` and `tkinter.messagebox`, both the system's own `#32770`.
CustomTkinter has its own drawn `CTkToplevel` popups, each opened at a random spot over the
window. Save As is the shell's dialog in all three.

**wxPython: native controls, so plain UIA** ([R/wx.R](R/wx.R)). wxMSW wraps Win32 controls, so
the tree has what a Win32 app has:
- The Edit is named "Procedure no." from the label before it.
- ListCtrl rows are ListItems named by their first column.
- Toolbar buttons are named from their short help, and notebook tabs are TabItems.

Three things needed care:
- **The sign-in `wx.Dialog` is a `#32770`.** The shared dialog guard took the login form for an
  unknown prompt and stopped the run. The sign-in window is now left out of the prompts.
- **A tab selected through UIA vetoed the wrong page.** `EVT_NOTEBOOK_PAGE_CHANGING` reported the
  tab under the mouse pointer, not the one selected, so the "Record not filled" veto misfired.
  The app vetoes in `PAGE_CHANGED` instead.
- **wxGrid's UIA provider is thin.** It is a Table of DataItems named like
  "Row 1, Column Procedure no.: CP-2026-0001". `rpa_find()` on a DataItem returns an element
  with no bounds and no patterns, so the runner:
  - reads the cells from an `rpa_inspect_tree()` walk;
  - checks the procedure number and MRN after each search (the F-pass read-back);
  - selects the row with a mouse click on the grid window's first row.

**Tkinter: one unnamed pane per widget** ([R/tk.R](R/tk.R)). Tk before 9.1 has no UIA provider.
UIA sees:
- the `TkTopLevel` window and its native menu bar (File, Actions);
- one `TkChild` Pane per widget, with an HWND and bounds but no name, role or value.

So the runner finds things by OCR and acts on the HWND under them. The PostMessage findings:
- **Posted text goes to Tk's focus widget, not to the HWND it was posted to.** Text posted to the
  password pane landed in the user field. The entry must be clicked first.
- **Posted messages jump the queue.** Windows hands out posted messages before hardware input, so
  text posted right after the click and Ctrl+A/Delete was sometimes handled first. It was then
  deleted, and the login failed with a wrong password. The runner waits for the input to settle,
  reads the field back with Ctrl+A, Ctrl+C, and fills it once more on a mismatch.
  - A masked Tk entry copies its bullets, so the password is checked by length, never printed.
- **A posted CR does not fire `<Return>`.** It is inserted as a character, so Enter is a real
  key.
- **A posted click does not press a `ttk.Button`.** Tk tracks the real pointer, so clicks are
  real too.
- **Tk 9's menu items have no names.** Tk draws them itself, so UIA lists the MenuItems with only
  their command ids (11, 12, 14). The runner clicks "Actions" through UIA, then reads the `#32768`
  popup by OCR.
  - The popup fades in, and OCR read "Export PDF..." as "Export POF...", so it matches "Export".

- **OCR of the window also reads what is over it.** The status line says "1 procedure found",
  and the first 9-round run checked for "procedure found". The "No procedure found" box opens over
  the window and contains the same two words. So when OCR read the window before the box was
  answered, CP-2026-9999 counted as found, and the run failed at "open". This happened in 6 of
  9 rounds on Tk 8.6 and 8 of 9 on Tk 9.0. The check now also requires that "No procedure" is
  not on screen.

Tk 8.6 and Tk 9.0 behaved the same for every other step.

**CustomTkinter: OCR, an image and keys.** UIA sees the same unnamed panes as Tk.
- **Faint placeholders.** OCR reads the "Password" placeholder but not "User ID" on the dark
  field. The User ID entry is placed from the layout, between the subtitle line and the Password
  entry.
- **Drawn popups are separate windows.** Each is a `TkTopLevel` captioned "CardioSys" at a random
  spot, read by OCR and answered by clicking the button's word.
  - OCR of the whole popup read "0K" but dropped "Yes" and "No" (white text on blue). The runner
    reads the button strip on its own at scale 3 before choosing.
  - Until it was answered, the popup's grab blocked every click in the main window.
  - **A popup at the top of the window was not recognised.** In round 9 a "Record not filled"
    popup opened over the tab strip. There, OCR put a stray letter in front of the message
    ("E Session will expire in 5 minutes."), so it did not start with any known prompt. The
    popup was never answered, and its grab blocked "Reports", Home and the next two rows. A
    probe build that opened every popup at the top showed the cause. Prompts are now matched
    anywhere in the line. As a backstop, the runner also brings the popup to the front before
    reading it. If OCR reads the prompt but not the button, it clicks by place: the bottom row
    of the popup's `TkChild` panes, left to right.
  - Every wait for a word on screen also answers any open popup or message box first.
- **Typed text was sometimes lost.** About 4 searches a run read back an empty field after
  typing, so the search needed a second attempt. The fill now reads the field back and types once
  more on a mismatch, which took the retried steps to 0.
- **Home** is an icon-only button, found by image template (`tk/home_icon.png`, which the app
  writes).
- **A masked `CTkEntry` copies nothing,** so the password is not read back there.

| Build | Access path | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Verdict |
|---|---|---|---|---|---|---|---|---|
| wx (`wx.ListCtrl`) | UIA | 99 / 9 / 0 | 307 | 0 | 0 | 99 | 4.7 / 7.0 | **S-pass** |
| wx-grid (`wx.grid.Grid`) | UIA, tree walk, mouse | 99 / 9 / 0 | 307 | 0 | 0 | 99 | 4.6 / 8.3 | **F-pass** |
| tk86 (Tk 8.6.15) | HWND, PostMessage, OCR | 99 / 9 / 0 | 315 | 0 | 0 | 99 | 7.8 / 9.5 | **F-pass** |
| tk90 (Tk 9.0.4) | HWND, PostMessage, OCR | 99 / 9 / 0 | 315 | 0 | 0 | 99 | 9.7 / 17.1 | **F-pass** |
| ctk (CustomTkinter 6.0) | OCR, image, keys | 99 / 9 / 0 | 312 | 0 | 0 | 99 | 10.9 / 17.1 | **F-pass** |

All runs used `9 --direct --fast --chaos 0.2 --seed 11`. Every Tk and CustomTkinter step was
also read back by OCR against the record (`label words` in the run log).

### Terminal apps: Textual and a .NET console loop, in conhost and Windows Terminal
Task 12 is CardioSys in a terminal, twice:
- **Textual** 8.2 ([tui/cardiosys_tui.py](tui/cardiosys_tui.py)): a full-screen text UI with
  inputs, buttons, tabs, a table and modal prompts, all drawn in character cells. It takes the
  mouse as well as keys.
- **A .NET 10 console menu loop** ([console/Program.cs](console/Program.cs)): prompts, a numbered
  menu, `[Y] Yes   [N] No` boxes and `File name (Enter = default, - = cancel):`, line by line.

Each ran in two hosts, launched explicitly so the default terminal setting stays as it is:
`conhost.exe` (the classic console window) and Windows Terminal 1.25 (`wt.exe -w new`).

**The screen is text, read through UIA TextPattern** ([R/tui.R](R/tui.R)). Neither host exposes
the app's widgets; both expose the screen buffer:
- conhost: one text element, automation id "Text Area", one range with every row padded to the
  console width.
- Windows Terminal: a `TermControl` element, one range per row.

New `rpa_text_read()` returns the rows with their screen rectangles, so a character cell maps to a
pixel for a click. `rpa_text_find()` finds text by row and column. The runner types with keys,
clicks Textual's fields, buttons and tabs by cell, and reads the screen back after each step.

**The window belongs to the terminal, not the app.** The pid of a console window is conhost's or
Windows Terminal's. The runner lists the processes under that host with the new
`rpa_process_descendants()`, takes the deepest `python.exe` or `CardioSysConsole.exe`, and checks
it against the pid the app writes in its "start" event. They matched in every run.

What needed care:
- **Typed text sometimes lost its start in Textual.** In 3 of about 200 Save As fills in the
  first runs, the path arrived without its first characters (`rs\lauye\...`, `\Users\...`), and
  the app saved to the wrong place. The suspected cause is Textual's Input: mouse-down starts a
  selection that every mouse move extends until the mouse-up is handled, so a late mouse event
  can select what was just typed. Waiting 0.3 s after the click did not stop it (2 more in the
  reruns); the read-back below caught both, and the retype fixed them.
- **The read-back of a scrolling field showed only its end.** A path longer than the field shows
  its last characters, so the check passed a path with a lost start. The runner now checks the
  end, presses Home, and checks the start. It also compares the path the app logs for the save
  with the typed one: `\Users\...` without `C:` lands on the right file and would otherwise pass.
- **Retyping needs a clear first.** A retry typed after text left in the field, so the app
  searched for `CPCP-2026-0001` and answered "No procedure found". The runner clears with Home,
  Ctrl+K, and the search read-back requires the field to hold the number and nothing else.
- **"No procedure found" counts only for this row's number.** Otherwise the answer to a bad
  search is taken as the expected not-found.
- **Windows Terminal keeps the tab after the app ends,** so the runner closes the window.

| Build | Host | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Verdict |
|---|---|---|---|---|---|---|---|---|
| Textual 8.2 | conhost | 99 / 9 / 0 | 296 | 1 | 0 | 99 | 6.9 / 13.9 | **S-pass** |
| Textual 8.2 | Windows Terminal | 99 / 9 / 0 | 295 | 0 | 0 | 99 | 7.2 / 13.2 | **S-pass** |
| .NET console | conhost | 99 / 9 / 0 | 312 | 0 | 0 | 99 | 5.3 / 7.8 | **S-pass** |
| .NET console | Windows Terminal | 99 / 9 / 0 | 309 | 0 | 0 | 99 | 5.0 / 6.3 | **S-pass** |

All runs used `9 --direct --fast --chaos 0.2 --seed 11`. Every row was read back from the screen
after search, open and each tab (594 read-backs a run). The Textual rows are from a rerun after
the read-back fix; the first runs had 2 failed saves in Windows Terminal and 1 wrong-path save
in conhost that the old check passed.

### Excel: a workbook driven by the UI and by COM, read back through Excel's own UIA properties
Task 13 is CardioSys as an Excel workbook ([excel/make_workbook.ps1](excel/make_workbook.ps1)
builds it). It has these sheets:
- **Procedures:** a 3,000-row table (30 real rows, then synthetic filler).
- **Home:** a Procedure no. cell (`ProcNo`), a status line, and the record's table row.
- **Four record sheets:** formulas that look the number up.

It ran in an Excel of the runner's own (`EXCEL.EXE /x`, Microsoft 365 16.0.20625), in two ways
([R/excel.R](R/excel.R)):
- **excel-ui** does what a user does:
  - the Name Box, to jump to `ProcNo` and to the record's row far down the table;
  - keystrokes into the cell;
  - the column's AutoFilter dropdown with its search box;
  - the sheet tabs;
  - Backstage (File > Export > Create PDF/XPS), then the "Publish as PDF or XPS" dialog.
- **excel-com** does the same through the object model, from a PowerShell helper
  ([excel/com_helper.ps1](excel/com_helper.ps1)): set `ProcNo`, `AutoFilter`, `Goto`, and
  `ExportAsFixedFormat`. The helper attaches by the workbook's moniker and checks that the
  instance is the runner's PID.

**Both are checked through UIA and against COM.** Excel publishes custom UIA properties by GUID,
outside the tree. New `rpa_uia_property()` and `rpa_excel_property()` read them. Every step was
read back three ways:
- **Cell values:** each cell the record shows, as a UIA DataItem value, against
  `procedures.csv` and against `Range.Text`.
- **Formulas:** at least one cell's `CellFormula` per step, against `Range.Formula`.
- **The filtered table:** `TableFullRowCount` (3,001, rows plus header) against
  `ListRows.Count`, and the record's `TableFullRowPosition` against the row `MATCH` finds. The
  grid itself then has only 2 rows.

Excel keeps no event log, so the adapter writes the "saved" event itself. The procedure number in
it comes from the PDF's own text (pdftools), not from what was typed.

What needed care:
- **Only visible cells are in the tree.** The grid is virtualised: a cell exists in UIA only while
  it is on screen. Reading a cell that is off screen first brings it into view (the Name Box, or
  `Goto` in the COM twin). Chaos scrolled the grid up to 2,800 rows away. `Worksheet.Activate`
  keeps that scroll, so the first COM run lost the status cell after 7 rows and failed 94 of 108
  rows. Jumping with `Goto Home!A1` fixed it.
- **The Formula Bar has no ValuePattern,** so typed text can't be read before Enter. The runner
  types into the `ProcNo` cell's own DataItem and reads the cell after Enter. Typing at the
  window instead put the number in B5: Excel had moved the selection.
- **The object model gives nulls, not errors, while a cell is being edited.** `Worksheets.Item`
  returned `$null` ("You cannot call a method on a null-valued expression"). The helper now
  waits for `Application.Ready` and reports "not ready" by name. The UI twin presses Escape
  before a step when Excel is not ready.
- **Backstage pages are not under BackstageView in the tree.** Export, Create PDF/XPS Document
  and the Create PDF/XPS button are found from the main window.
- **Excel's own environment chaos.** Excel shows no warnings, so `--chaos` here is the chance
  that before a step another sheet is activated, the grid scrolled far down, or a random cell
  selected, all through COM: 107 times a run.

| Build | Path | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Verdict |
|---|---|---|---|---|---|---|---|---|
| Excel 16.0.20625 | UI (Name Box, AutoFilter, tabs, Backstage) | 99 / 9 / 0 | 100 | 0 | 0 | 99 | 44.0 / 49.5 | **S-pass** |
| Excel 16.0.20625 | COM, with UIA read-back | 99 / 9 / 0 | 9 | 0 | 0 | 99 | 21.7 / 24.1 | **S-pass** |

Both used `9 --direct --fast --chaos 0.2 --seed 11`. Each run made 891 UIA read-backs: 3,366
cells, 495 formula comparisons and 99 filtered-table checks, with 0 differences from COM or the
data.
- **Dialogs.** The UI run's dialogs are 91 "already exists, replace it?" prompts from the Publish
  dialog and 9 "No procedure found" status lines. `ExportAsFixedFormat` replaces a file without
  asking.
- **Not run.** The VBA UserForm variant needs "Trust access to the VBA project object model",
  which was left off.

### HTML canvas: the DOM is there, the content is not
Task 14 is CardioSys drawn on one `<canvas>`, in the same Electron build as before: `--canvas`
loads [electron/canvas/](electron/canvas/canvas.js) instead of the DOM renderer. Every view is
drawn with the 2D context: sign-in, home, the record and its tabs, the Reports table and the
in-app warnings. Click targets are kept in a list of rectangles, and keys go to the focused field
that the page draws. The workflow, data, chaos and event log are the same as the Electron build;
the log goes to `canvas-events.jsonl`. The session warning and Save As stay native.

This separates "DOM present, content absent" from what a remote desktop adds. The page's pixels
are local and lossless, so nothing here comes from compression, scaling or latency. What remains
is a robot that can see the page load but can't read it.
- **CDP, for the page load only.** The adapter ([R/canvas.R](R/canvas.R)) connects once at sign-in.
  It waits for `readyState` and a sized canvas, then checks that the DOM holds no content, and
  closes the session:
  `{"elements":2,"tags":"CANVAS SCRIPT","text":0,"inputs":0,"canvas":"1164x741"}`.
  UIA has nothing either: only Chrome's panes (`Chrome_WidgetWin_1`, `Intermediate D3D Window`).
- **After that, OCR, mouse clicks and unicode `SendInput`.**
  - Fields are found from their labels.
  - The canvas takes `keypress` events, so unicode typing works.
  - Each warning is read by OCR of its box and answered by clicking the button's word.

**Every typed value is read back twice.**
1. **By clipboard.** Ctrl+A, Ctrl+C on the field. The page copies a field as an `<input>`
   would, but never the password.
2. **By OCR of the field on its own, at scale 3.** Whole-window OCR did not read the home
   field's text at all.

A mismatch types once more. That happened twice in 108 rows: the clipboard came back empty both
times, and the second typing read back right.

What needed care:
- **White on blue.** Whole-window OCR at scale 2 missed "Search", "Log in" and the warnings'
  primary buttons. Each blue button's strip is read on its own at scale 3.
- **A monospaced field with a caret next to the text.** The first build drew fields in Consolas,
  with the caret touching the last character. OCR read "CP-2026-0031" as "cp-2026-0031" or
  dropped it. Fields now use Segoe UI with a 1 px caret 5 px clear of the text.
- **OCR confusions.** "cardio1" reads as "cardiol", "Iyer" as "lyer", and "M1109993" as
  "MI 109993". Values are compared on a folded form: no spaces, upper case, O→0, and I/L/|/!→1.
  - In the first trial, Open looked for the row by the patient's exact name. It failed on
    "Lina Iyer", and the run went on to fail Home. The row is now found by its folded procedure
    number, taking the lowest match on screen.
  - Home does nothing if the home view is already up.
- **Grey status text.** "Saved CP-2026-0017_cath_report.pdf" is small and grey. Whole-window OCR
  read "Saved" without the file name, so the first trial failed one row with the PDF on disk: a
  log mismatch, caught. The line is now read on its own at scale 3. It must hold "Saved" and the
  record's number.
- **Evidence on failure.** Each failed attempt leaves a screenshot and the OCR read beside it
  (`steps/<proc>_<step>_attempt_<n>_ocr.txt`). This uses a new `ctx$on_fail` hook in `cis_step()`.

| Build | Access path | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | p95 step | Label words read | Verdict |
|---|---|---|---|---|---|---|---|---|---|---|
| Electron, canvas only | CDP at load, then OCR + `SendInput` | 99 / 9 / 0 | 331 | 0 | 0 | 99 | 28.6 / 39.2 | 3.98 s (n = 801) | 3267 / 3267 | **F-pass** |

This used `9 --direct --fast --chaos 0.2 --seed 11`.
- **Reads.** 5,400 OCR reads, p95 406 ms.
- **Every step read back against the record.** Search must show the row's procedure number and
  MRN. Open must show the patient's name. Haemodynamics must show LVEF and cardiac output, and
  Medications the first drug. Save must show its "Saved" line, and Home the empty table.
- **Dialogs.** 115 native session warnings, 99 native "already exists, replace it?" prompts,
  and 117 in-canvas warnings: 81 "Record not filled", 27 "Unsigned report" and 9 "No procedure
  found".
- **Slow.** Rows take about 29 s, against 11 s for CustomTkinter. Each field is typed, copied
  back and read again, and each blue button costs an extra OCR pass.

### WinUI 3: packaged by AUMID and unpackaged, driven by UIA
Task 15 is CardioSys in WinUI 3 (Windows App SDK 2.7.2, .NET 10), started from
`dotnet new winui-navview`. It has a NavigationView with Home and Reports, the record in a TabView,
a MenuBar with Actions → Export PDF..., and the in-app warnings as ContentDialogs. The source is in
[winui/CardioSysWinUI/](winui/CardioSysWinUI/CardioSys.cs), and [winui/README.md](winui/README.md)
has the build. One source makes two builds:
- **Packaged.** Registered from its loose layout (`dotnet run`, Developer Mode on) and started
  through `shell:AppsFolder\CardioSysWinUI_ff0rvq9qncd02!App`. There is no exe to start and no
  child process to keep: explorer hands the AUMID to the app model. The adapter takes the pid from
  the sign-in window. An app started this way gets no command line, so it reads its switches
  (chaos, seed, log path) from `%TEMP%\cardiosys\winui-options.txt`.
- **Unpackaged.** The same project published self-contained (`WindowsPackageType=None`,
  `WindowsAppSDKSelfContained=true`) and started as a plain exe with a command line.

What WinUI puts in the robot's way ([R/winui.R](R/winui.R)):
- **Popups are windows of their own.** The Report type dropdown and the Actions flyout open in a
  window of class `Microsoft.UI.Content.PopupWindowSiteBridge` ("Pop-upHost") with the app's pid.
  EnumWindows lists it as a top-level window, but in UIA it sits under the main window, not under
  the desktop. A search from the desktop root found none; a search two levels under the main
  window found it.
- **ContentDialogs are drawn in the main window.** "No procedure found", "Record not filled" and
  "Unsigned report" have no window and no `#32770`. Each is a `Window` of class `Popup` three
  levels under the main window. The dialog's title ("Unsigned report") also matches the prompt
  patterns, so the adapter takes the longest matching text as the message. The session warning
  and Save As stay native.
- **Export by mouse.** Export PDF... calls GetSaveFileNameW on the UI thread, so a UIA Invoke on
  the menu item doesn't return until Save As closes. It is clicked with the mouse.
- **Tab tear-out, once a round.** The Haemodynamics tab is dragged out of the TabView into a
  window of its own ("CardioSys — WinUI tab"), and closing that window puts the tab back. This
  happened 9 of 9 times in each build, and matched the app's log. Entering a tab can raise the
  chaos session warning about 0.7 s later, which in the first full run landed mid-drag and
  swallowed it: one retried step a round. The tab is now selected in a step of its own before the
  drag.
- **Minimise and restore with the dropdown open, once a round.** The dropdown came back with the
  window and took the click every time. No popup stayed shown while the window was minimised.

**Ghost popups (a WinUI bug).** After a minimise and restore, WinUI shows the app's popup windows
again, empty, over the combo box (613,475–913,618 on this screen). They stay until the app exits.
Neither Esc nor a click elsewhere hides them, opening the dropdown makes a new popup window beside
them, and a plain minimise and restore added one more. They take mouse clicks: in round 4 of an
earlier run a ContentDialog's Yes button lay under one, and the run stopped there. A probe on the
same window confirmed it: a mouse click on Yes did nothing, and UIA Invoke on the same button
worked. Before each mouse click the adapter now checks whether one of the app's popup windows
covers the target's centre. If one does, it presses the target through UIA (Invoke, Expand or
Select) and counts it. A popup counts as open only when it holds the item being looked for.

| Build | Launch | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Cold start (app's own figure) | Clicks pressed through UIA past a ghost | Verdict |
|---|---|---|---|---|---|---|---|---|---|---|
| WinUI 3, packaged | AUMID via `shell:AppsFolder` | 99 / 9 / 0 | 325 | 0 | 0 | 99 | 18.0 / 33.9 | 2.88 s (1531 ms) | 121 | **S-pass**, < 3.0% |
| WinUI 3, unpackaged | self-contained exe | 99 / 9 / 0 | 314 | 0 | 0 | 99 | 17.6 / 33.7 | 1.49 s (1200 ms) | 31 | **S-pass**, < 3.0% |

This used `9 --direct --fast --chaos 0.2 --seed 11`.
- **Cold start** is from launch to the sign-in window; the app's own figure is from its process
  start to its first window. One start per build. The packaged start spends about 1.35 s in
  explorer and the app model before the process exists; the exe spends about 0.3 s.
- **Dialogs.** Each build answered 109 native session warnings and 117 ContentDialogs: 81 "Record
  not filled", 27 "Unsigned report" and 9 "No procedure found". The rest are native "already
  exists, replace it?" prompts: 99 for the packaged build, and 88 for the unpackaged one, whose
  first round wrote new files.
- **Ghosts.** A second after the report type was picked, an empty popup window was still shown in
  60 of 99 exports in the packaged build and in 19 of 99 in the unpackaged build.

### CefSharp: WinForms and WPF, with and without a DevTools port
Task 16 hosts the Electron renderer page in CefSharp 158 (Chromium 158) on .NET 10, once in the
WinForms control and once in the WPF control ([cefsharp/](cefsharp/README.md)). The page is
served from `https://cardiosys.app/` by a scheme handler and talks to the host through
`CefSharp.PostMessage`. The host shows the session warning as a MessageBox, runs the native Save
As, writes the PDF, and puts "Saved <file>" in its status bar. Two switches make four variants
per host: `--cdp-port` sets `CefSettings.RemoteDebuggingPort` (left unset, as a vendor would ship
it), and `--a11y` adds `--force-renderer-accessibility`.

The adapter ([R/cefsharp.R](R/cefsharp.R)) is not told which variant it has. At sign-in it finds
its way in, in this order:
1. **A DevTools port in the app's own process.** It reads the pid's listening TCP ports from
   `netstat -ano` and asks each for `/json/version`. If one answers, the page is driven over CDP
   with the Electron adapter. Only the `-cdp` variants opened a port, and nothing else listened.
2. **The page in UIA.** The sign-in box found by its DOM id `user`, under a RootWebArea. The
   page is then driven with the WebView2 UIA adapter.
3. **Pixels.** OCR, mouse clicks and unicode `SendInput`, built like the canvas adapter.

What each host gives a robot without a port:
- **WinForms** draws Chromium in a child window, and the page is in UIA with or without
  `--force-renderer-accessibility` (29 elements under the window, 0 Image). Chromium turns its
  accessibility tree on when a UIA client asks, so the switch changed nothing here.
- **WPF** renders offscreen into a WPF bitmap. UIA sees 15 elements, the page being one Image,
  with or without the switch: the switch builds Chromium's tree, but the WPF control does not
  expose it. Without a port only OCR is left.

What needed care:
- **Bring the window forward before CDP clicks.** CDP signs in without the window in front, but
  `rpa_web_click()` sends real mouse input at a screen point. In the first full run a maximised
  IDE window was in front, and winrpa's covered-click check refused the first tab click in three
  `-cdp` variants and stopped them (item 9 below, as designed). The adapter now focuses the app
  window at sign-in.
- **The caret changes what OCR reads.** The WPF field is read back after typing. With the caret
  right after the text, OCR dropped the last digit ("CP-2026-001" for "CP-2026-0014"); with the
  caret moved to the start, it read "CP" as "PP". The first full OCR runs failed 55 and 80 of 108
  rows this way, every one stopped at the field with a screenshot and the OCR read beside it, and
  0 log mismatches. The adapter now presses Tab after the clipboard readback, so the field is
  read with no caret in it.
- **Folded compares.** OCR read the MRN "M4785060" as "M478S060", so S→5 joins the folded form.
- **The home check.** After a failed step the home view can be up with results in its table, so
  its empty-table hint is missing. Home is now recognised by its "Procedure no." label.

| Build | Port | `--force-renderer-accessibility` | Access path found | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Verdict |
|---|---|---|---|---|---|---|---|---|---|---|
| WinForms | 9237 | off | CDP + UIA | 99 / 9 / 0 | 309 | 0 | 0 | 99 | 8.5 / 13.3 | **S-pass**, < 3.0% |
| WinForms | 9237 | on | CDP + UIA | 99 / 9 / 0 | 309 | 0 | 0 | 99 | 8.4 / 16.7 | **S-pass**, < 3.0% |
| WinForms | none | off | UIA | 99 / 9 / 0 | 309 | 0 | 0 | 99 | 9.8 / 15.9 | **S-pass**, < 3.0% |
| WinForms | none | on | UIA | 99 / 9 / 0 | 309 | 0 | 0 | 99 | 8.7 / 14.7 | **S-pass**, < 3.0% |
| WPF | 9238 | off | CDP + UIA | 99 / 9 / 0 | 309 | 0 | 0 | 99 | 7.4 / 11.2 | **S-pass**, < 3.0% |
| WPF | 9238 | on | CDP + UIA | 99 / 9 / 0 | 309 | 0 | 0 | 99 | 6.4 / 11.3 | **S-pass**, < 3.0% |
| WPF | none | off | OCR + `SendInput` | 99 / 9 / 0 | 309 | 0 | 0 | 99 | 36.0 / 47.0 | **F-pass** |
| WPF | none | on | OCR + `SendInput` | 99 / 9 / 0 | 309 | 0 | 0 | 99 | 33.5 / 43.1 | **F-pass** |

This used `9 --direct --fast --chaos 0.2 --seed 11`.
- **Dialogs.** Each run answered 104 native session warnings, 88 native "already exists,
  replace it?" prompts, and 117 in-page warnings: 81 "Record not filled", 27 "Unsigned report"
  and 9 "No procedure found".
- **OCR runs.** 5,565 and 5,555 OCR reads, p95 654 and 676 ms; p95 step 4.90 and 4.74 s
  (n = 801 each); every label word read (3267 / 3267). Every step is read back as on the canvas:
  the results row's number and MRN, the banner's number and procedure, a field only that tab shows, the
  "Saved" line and the home view. Typing was repeated 13 and 8 times, each because Ctrl+C on the
  field came back empty; the second typing read back right every time, and no step was retried.

### UWP on .NET 10: a frame from another process, a picker from a third, and suspension
Task 17 is CardioSys as a UWP app (Windows.UI.Xaml) on .NET 10, not .NET Native. It runs in an
AppContainer with no capabilities and is registered from its loose layout with
`Add-AppxPackage -Register`. It has a NavigationView with Home and Record, the record in a Pivot,
a MenuBar with Actions → Export PDF..., and a FileSavePicker for the PDF. The source is in
[uwp/CardioSysUwp/](uwp/CardioSysUwp/CardioSys.cs), and [uwp/README.md](uwp/README.md) has the
build and the register and remove commands.

Three processes share each row ([R/uwp.R](R/uwp.R)):
- **The window found by title is not the app's.** "CardioSys — UWP ‎- CardioSys" (the shell adds
  a U+200E mark) is an `ApplicationFrameWindow` owned by ApplicationFrameHost.exe, which hosts
  every UWP window on the desktop. The app's `Windows.UI.Core.CoreWindow` is a child of the
  frame, so `rpa_windows()` does not list it. The adapter finds the frame by title, descends at
  most two levels to the CoreWindow, and takes the pid from there. It checks that the pid is
  CardioSysUwp.exe, because the runner kills `ctx$pid` at the end.
- **Save As belongs to PickerHost.exe.** The FileSavePicker is a `#32770` "Save As" window of
  PickerHost.exe. Its "already exists, replace it?" prompt belongs to the same process. The
  adapter finds both by process image. The click guard needed no change: every window between
  the hit point and the picker's root has the picker's pid, which is also the target's.
- **Launched by AUMID.** `explorer.exe shell:AppsFolder\CardioSysUwp_ff0rvq9qncd02!App` starts it
  with no command line, so the switches go to `options.txt` in the package's `LocalState` folder.
  The event log is written there too, and the runner reads it from there
  (`options(cis.events_file.uwp = ...)`).

Where the rest of the UI lives:
- **The MessageDialog is outside the frame.** The session warning is a top-level `Shell_Dialog`
  window titled "CardioSys", in the app's own process. The frame's tree does not contain it. While
  it is up, the CoreWindow reports `IsEnabled = FALSE`, and every find in the page times out. In
  the first trial nothing answered it, and every row after the first failed. The adapter now looks
  for a `Shell_Dialog` of the app's pid before looking in the page.
- **ContentDialogs and flyouts are in different places.** "No match", "Record not filled" and
  "Unsigned report" are drawn in a `Popup` inside the CoreWindow. The Actions flyout opens in a
  `Xaml_WindowedPopupClass` "PopupHost" window under the frame, so Export PDF... is found from the
  frame and not from the CoreWindow.
- **Result rows have no name.** The ListView row is an unnamed ListItem, so the adapter clicks its
  `CP-2026-0001` Text. That match must be exact: the page's hint text, "…e.g. CP-2026-0001.", also
  contains the number.

**Minimise and suspend, once a round.** The adapter minimises the frame on the first found row
and waits for the app to log `suspend`. It then tries one UIA find into the page, restores the
frame, and waits for `resume`. Windows suspended the app within 0.1 s of the minimise in all
9 rounds, and it logged `resume` within 0.1 s of the restore. The find into the suspended app
failed in 8 of 9 rounds, because the app's UI thread is frozen and its UIA provider cannot answer.
It succeeded once, probably before the suspension had taken full effect.

| Build | Launch | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Cold start (app's own figure) | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| UWP, .NET 10, x64 | AUMID via `shell:AppsFolder` | 99 / 9 / 0 | 317 | 0 | 0 | 99 | 13.8 / 20.1 | 1.37 s (68 ms) | **S-pass**, < 3.0% |

This used `9 --direct --fast --chaos 0.2 --seed 11`.
- **Dialogs.** The run answered 104 session warnings (MessageDialog) and 117 ContentDialogs:
  81 "Record not filled", 27 "Unsigned report" and 9 "No procedure found". The remaining 96 were
  the picker's "already exists" prompts. The 8-row trial had written the first 8 PDFs, so those
  8 rows met the prompt in every round, and the other 3 rows met it from round 2 on.
- **Cold start** is from launch to the sign-in frame. The app's own figure is 68 ms from its
  process start to its first page.

### Avalonia and Uno: Skia-drawn windows, one HWND each, peers only for what is on screen
Task 18 is CardioSys in two .NET 10 toolkits that draw every control themselves with Skia:
**Avalonia 12.2** (from the `avalonia.mvvm` template) and **Uno Platform 7.0** (from the
`unoapp` template), with Uno built twice: its **Skia desktop head** and its **WinAppSDK head**
(real WinUI 3 underneath). Each build takes the same switches: `--no-ids` drops every
AutomationId, `--rows 20000` puts the procedures in a 20,000-row virtualised list, and `--ecg`
adds a drawn ECG strip with no automation peer that must be clicked before Export is allowed.
The sources are in [avalonia/](avalonia/CardioSys.cs) and [uno/](uno/CardioSys.Uno/CardioSys.cs);
each README has the template command, the build and the run lines.

What the robot meets ([R/avalonia.R](R/avalonia.R), [R/uno.R](R/uno.R)):
- **One HWND per window, everything else is a peer.** Avalonia's main window is class
  `MainWindow`; its message boxes are separate Avalonia windows of class `Window` named
  "CardioSys", not `#32770`, so the native dialog handler skips them and the adapter answers
  them. Uno Skia puts the whole app in one `UnoPlatformRegularWindow`: its ContentDialogs are a
  `Popup` drawn inside that window, as on the WinAppSDK head.
- **"Record not filled" is drawn in the page.** On Avalonia it is an overlay in the main
  window; on Uno it is a ContentDialog. Both are found by their text and answered with a mouse
  click on the button.
- **Rows are not selectable through UIA.** Avalonia's DataGrid rows have no Grid, SelectionItem
  or ItemContainer pattern, so a row is selected only by a real click on one of its cells.
- **Without AutomationIds** everything is found by name, control type and place: Home is the
  leftmost unnamed toolbar button, the status is the lowest Text, and the results are the only
  DataGrid (Avalonia) or List (Uno).
- **The ECG strip has no peer at all.** It is clicked by position, between its label above and
  the "Documents" heading below.

**The 20,000-row list needs a different route on each toolkit.** Search reports "Found at row
N"; only the 10 or so rows on screen have peers.
- *Uno WinAppSDK:* `rpa_find_item()` (ItemContainerPattern) finds the unrealised row and
  scrolls it into view, as on WinUI 3.
- *Avalonia:* there is no pattern to reach the row, so the adapter scrolls with the mouse wheel.
  Avalonia scrolls about 1.5 rows per notch however large the delta, so the adapter sends one
  big delta toward the row and corrects from what is then on screen: 638 wheel events for the
  99 rows, about 6 a row.
- *Uno Skia:* `rpa_find_item()` returns nothing although the list offers ItemContainerPattern,
  and one wheel event moves at most about a screenful (9 rows) whatever its delta; 100 events
  sent together were ignored. Reaching row 7,342 by wheel took over 60 s and failed, and the
  trial run was stopped by its timeout. The list has no scroll bar peer, and dragging where the
  scroll bar is drawn moved the list unpredictably. Its ScrollPattern does work, but winrpa had
  no call for it, so `rpa_scroll_percent()` was added (fixed-in-winrpa row 32). The adapter now
  jumps to the row's percent and finds it among the realised rows: 4 rows took 4.9 s each with
  no wheel events, and the 9-round run used 99 jumps and no wheel events.

| Build | Variant | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Cold start | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| Avalonia 12.2 | `avalonia` | 99 / 9 / 0 | 313 | 0 | 0 | 99 | 5.7 / 11.5 | 1.04 s | **S-pass**, < 3.0% |
| Avalonia 12.2 | `avalonia-noids` | 99 / 9 / 0 | 313 | 0 | 0 | 99 | 5.6 / 10.8 | 1.62 s | **S-pass**, < 3.0% |
| Avalonia 12.2 | `avalonia-20k` | 99 / 9 / 0 | 313 | 0 | 0 | 99 | 8.6 / 18.1 | 1.59 s | **S-pass**, < 3.0% |
| Avalonia 12.2 | `avalonia-ecg` | 99 / 9 / 0 | 313 | 0 | 0 | 99 | 5.5 / 10.6 | 1.63 s | **S-pass**, < 3.0% |
| Uno 7.0, Skia head | `uno-skia` | 99 / 9 / 0 | 313 | 0 | 0 | 99 | 5.6 / 10.3 | 2.81 s | **S-pass**, < 3.0% |
| Uno 7.0, Skia head | `uno-skia-noids` | 99 / 9 / 0 | 313 | 0 | 0 | 99 | 5.7 / 14.9 | 1.54 s | **S-pass**, < 3.0% |
| Uno 7.0, Skia head | `uno-skia-20k` | 99 / 9 / 0 | 313 | 0 | 0 | 99 | 6.0 / 10.6 | 1.48 s | **S-pass**, < 3.0% |
| Uno 7.0, Skia head | `uno-skia-ecg` | 99 / 9 / 0 | 313 | 0 | 0 | 99 | 5.7 / 10.4 | 1.34 s | **S-pass**, < 3.0% |
| Uno 7.0, WinAppSDK head | `uno-winappsdk` | 99 / 9 / 0 | 313 | 0 | 0 | 99 | 4.7 / 5.6 | 0.39 s | **S-pass**, < 3.0% |
| Uno 7.0, WinAppSDK head | `uno-winappsdk-20k` | 99 / 9 / 0 | 313 | 0 | 0 | 99 | 5.8 / 10.7 | 0.69 s | **S-pass**, < 3.0% |

This used `<variant> 9 --direct --fast --chaos 0.2 --seed 11` for each variant.
- **Dialogs.** The seed makes every variant meet the same 313: 104 session warnings, 81
  "Record not filled", 27 "Unsigned report", 9 "No procedure found" and 92 "already exists"
  prompts in Save As (a native `#32770` on all three builds). On Avalonia the warnings are
  Avalonia windows and "Record not filled" is an overlay; on Uno all of them are ContentDialogs.
- **ECG strip.** It was clicked by position on all 99 found rows of each `-ecg` run; no export
  was refused.
- **Cold start** is from launch to the sign-in window.
- **WinAppSDK runs, first attempt.** Both stopped at the first Log in click: the Claude desktop
  app's window was in front of the sign-in window, and winrpa's click guard refused to click
  through it ("covered by another window"). The Uno adapter now brings the sign-in window to the
  front before logging in, as several other adapters already do, and both runs were repeated.
  That line was added after the Skia runs, which did not need it.

### .NET MAUI: native pages and Blazor Hybrid, one WinUI window each
Task 19 is CardioSys as two .NET MAUI 10 apps, both unpackaged and targeting only
`net10.0-windows10.0.19041.0`: **native MAUI pages** (from `dotnet new maui`; WinUI 3 underneath,
every control made by a MAUI handler) and **MAUI Blazor Hybrid** (from `dotnet new maui-blazor`;
a Razor component in a BlazorWebView, so WebView2 inside the WinUI host). The native app takes
`--no-ids` and `--rows 20000`. The Blazor page reproduces the Electron renderer's DOM and is
driven twice: over CDP (`--cdp-port`, passed to WebView2 through
`WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS`) and over UIA alone. The sources and build lines are in
[maui/](maui/README.md).

What the robot meets ([R/maui.R](R/maui.R)):
- **The password box takes SetValue and ignores it.** A MAUI password Entry on Windows is a
  plain `TextBox` that masks itself; UIA does not mark it IsPassword. SetValue put
  "Test-1234" in it, in clear, and the value read back unchanged, but the app's password stayed
  empty, because MAUI rebuilds the password from keystrokes. Every login failed with "Wrong user
  ID or password." and the first trial stopped at the login. `rpa_type(secret = TRUE)` now
  uses SetValue only on a control that says it is a password (fixed-in-winrpa row 33).
- **`DisplayAlertAsync` is a ContentDialog in the window,** a `Popup` in the window's own tree
  and no `#32770`. The native app uses it for every warning. The Blazor app uses it for the
  session warning and the login failure; "No procedure found", "Record not filled" and "Unsigned report" are the
  page's modal. So the Blazor window has two dialog systems, and the adapter tries the
  ContentDialog through UIA before the page's modal over CDP or UIA.
- **AutomationId propagation.** Ids on Entries, Buttons, Labels, the CollectionView and toolbar
  items reach UIA. Ids on Layouts and a Border do not: the sign-in `VerticalStackLayout`, the
  search `HorizontalStackLayout` and the results `Border` are not in the tree under their ids.
  Without ids, Home is the top-most unnamed command-bar button (the NavigationPage's Back button
  is named "Back" and pops the page without the app's Home logic) and the status is the lowest
  Text.
- **The record** is a TabbedPage on a NavigationPage: its tabs are NavigationView items, and
  Export PDF... is in the command bar's "More" overflow, clicked once the flyout is on screen.
- **20,000 rows.** The CollectionView is virtualised; Search reports "Found at row N". The
  adapter jumps near the row with `rpa_scroll_percent()` and clicks it among the realised rows:
  99 jumps, no wheel events and no wrong-row selections in the 9-round run.

| Build | Variant | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Cold start | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| MAUI 10, native pages | `maui` | 99 / 9 / 0 | 312 | 0 | 0 | 99 | 5.3 / 6.3 | 0.61 s | **S-pass**, < 3.0% |
| MAUI 10, native pages | `maui-noids` | 99 / 9 / 0 | 312 | 0 | 0 | 99 | 5.3 / 6.2 | 0.97 s | **S-pass**, < 3.0% |
| MAUI 10, native pages | `maui-20k` | 99 / 9 / 0 | 312 | 0 | 0 | 99 | 7.2 / 8.2 | 0.91 s | **S-pass**, < 3.0% |
| MAUI 10, Blazor Hybrid | `maui-blazor` (CDP) | 99 / 9 / 0 | 312 | 0 | 0 | 99 | 3.9 / 6.0 | 0.86 s | **S-pass**, < 3.0% |
| MAUI 10, Blazor Hybrid | `maui-blazor-uia` | 99 / 9 / 0 | 312 | 0 | 0 | 99 | 6.9 / 8.6 | 0.81 s | **S-pass**, < 3.0% |

This used `<variant> 9 --direct --fast --chaos 0.2 --seed 11` for each variant.
- **Dialogs.** Every variant met the same 312: 104 session warnings, 81 "Record not filled",
  27 "Unsigned report", 9 "No procedure found" and 91 "already exists" prompts in Save As (a
  native `#32770` in both apps).
- **Cold start** is from launch to the sign-in window.

### Tauri 2: a release build, an injected DevTools port, and a port collision
Task 20 is CardioSys as a **Tauri 2 release build** (`cargo tauri build --no-bundle`, a 9 MB
exe): the Electron renderer compiled into a Rust host and shown in the system WebView2. The
`window.cis` bridge is an initialization script that calls Rust commands, and the message boxes
and Save As come from `tauri-plugin-dialog`. The sources and build lines are in
[tauri/](tauri/README.md).

The survey's open question was whether a Tauri release build honours an injected CDP port.
**It does.** A release build has no DevTools of its own, but WebView2 reads
`WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS` from the host's environment at start-up, so
`--remote-debugging-port` there opens the port. The CDP variants therefore pass over CDP, and
UIA alone is a variant of its own.

What the robot meets ([R/tauri.R](R/tauri.R)):
- **`rpa_launch(env = )` did nothing on Windows.** The variable has to reach the app and only
  the app, and winrpa passed `env` to `system2()`, which on Windows adds the `NAME=VALUE`
  strings to the command line after the program name. The app got them as arguments and opened
  no port (fixed-in-winrpa row 34).
- **New process names.** The host is `cardiosys-tauri.exe` with window class `Tauri Window`, and
  the page runs in `msedgewebview2.exe`. Tauri does not copy `document.title` to the window, so
  the bridge sends each new title to the host: "CardioSys — Sign in", then "CardioSys — Tauri".
- **The dialogs are Electron's again.** The plugin's TaskDialog and the common Save As are
  `#32770` windows owned by the host, so the Electron adapter answers them unchanged.
- **Port 0** makes Chromium pick a free port and write it to `DevToolsActivePort` in the
  WebView2 profile (`%LOCALAPPDATA%\app.cardiosys.tauri\EBWebView`). A fixed port writes no such
  file, so a robot can only learn the port from the file when it asked for port 0.
- **A taken port is not an error.** With another process listening on 127.0.0.1:9240, WebView2
  listened on [::1]:9240 instead and said nothing. `rpa_web_connect(9240)` dials 127.0.0.1, so it
  reached the other process: here a silent holder that timed out, but a second browser on that
  port would have been driven in the app's place. The adapter now reads `/json/list` on both
  loopback addresses and connects to the one that lists `http://tauri.localhost/`.
  `rpa_web_connect(host = "[::1]")` works; `"::1"` without brackets does not.
  `electron_adapter()` takes the host for this.
- **The fallback was never needed.** If neither address serves the page, the adapter closes the
  app and starts it again on port 0. No run got that far.

| Build | Variant | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Cold start | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| Tauri 2 release | `tauri` (CDP at 127.0.0.1:9240) | 99 / 9 / 0 | 323 | 0 | 0 | 99 | 3.0 / 3.9 | 0.32 s | **S-pass**, < 3.0% |
| Tauri 2 release | `tauri-port0` (CDP on the port from DevToolsActivePort) | 99 / 9 / 0 | 323 | 0 | 0 | 99 | 3.0 / 3.9 | 0.32 s | **S-pass**, < 3.0% |
| Tauri 2 release | `tauri-busy` (127.0.0.1:9240 held; CDP at [::1]:9240) | 99 / 9 / 0 | 323 | 0 | 0 | 99 | 3.1 / 5.7 | 0.35 s | **S-pass**, < 3.0% |
| Tauri 2 release | `tauri-uia` (no port) | 99 / 9 / 0 | 323 | 0 | 0 | 99 | 3.5 / 4.4 | 0.33 s | **S-pass**, < 3.0% |

This used `<variant> 9 --direct --fast --chaos 0.2 --seed 11` for each variant.
- **Dialogs.** Every variant met the same 323: 115 session warnings, 81 "Record not filled",
  27 "Unsigned report", 9 "No procedure found" and 91 "already exists" prompts in Save As.
- **The port holder** is a PowerShell `TcpListener` on 127.0.0.1 only, so no firewall prompt.
  The runner stops it by its process id when the run ends.
- **Cold start** is from launch to the sign-in window.

### Wails v3 and Neutralinojs: two more WebView2 hosts, two more IPC models
Task 21 puts the same Electron page in two more WebView2 hosts, both release builds with
DevTools off. **Wails v3.0.0** is a Go host (a 10 MB exe). `window.cis` calls bound Go methods
through the Wails runtime: each call is a `fetch` POST to `/wails/runtime`, which the host
answers from WebView2's WebResourceRequested event. **Neutralinojs 6.11** is the stock 2.5 MB
`neutralino` binary with no host code of ours. `window.cis` is page script that calls
Neutralino's native API (`os`, `filesystem`, `window`) as JSON over a WebSocket. The binary
serves both that socket and the page on a random 127.0.0.1 port. The sources and build lines
are in [wails/](wails/README.md) and [neutralino/](neutralino/README.md); both adapters are in
[R/wails.R](R/wails.R).

What the robot meets:
- **Wails discards an injected DevTools port (finding).** Wails' WebView2 loader sets
  `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS` (and the other `WEBVIEW2_*` variables) to empty in its
  own process before it creates the browser, in every build. Its source says this is meant to
  stop environment and registry overrides. So the route that opened CDP for Tauri opens
  nothing here: with the variable set for port 9241, neither 127.0.0.1 nor [::1] answered. Only
  the app can ask for a port, through `Options.Windows.AdditionalBrowserArgs`. The test build
  does that when it is started with `--remote-debugging-port N`, as a shipped debug switch
  would. A robot facing a Wails app it did not build gets UIA only.
- **Neutralino honours it,** as Tauri does: the variable opens 9242, and `/json/list` lists the
  page as `http://127.0.0.1:<port>/`. That loopback URL is all the adapter can match on, so it
  checks the page URL pattern rather than a host name of its own, unlike `tauri.localhost` and
  `wails.localhost`.
- **New window classes.** `WailsWebviewWindow` and `Neutralinojs_webview`. Neither host copies
  `document.title` to the window, so each bridge sends each new title: "CardioSys — Sign in",
  then "CardioSys — Wails" or "CardioSys — Neutralino".
- **Wails' Save As builder has no title setter.** `SetMessage` is for macOS, so the first trial's
  Save As was titled "Save As", and the runner rightly refused to answer a dialog it did not
  know. The title has to go in through `SetOptions(&SaveFileDialogOptions{Title: ...})`.
- **The dialogs are Electron's again.** Message boxes are MessageBox windows and Save As is the
  common dialog, all `#32770` windows of the host process, so `electron_adapter()` and
  `webview2_uia_adapter()` answer them unchanged. Both hosts expose the page's DOM ids through
  UIA (`RootWebArea`, `user`, `pass`) as soon as the sign-in window is up.
- **No winrpa change.** `tauri_endpoint_is_app()` now takes the page as a regex, so one check
  serves all three hosts.

| Build | Variant | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Cold start | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| Wails v3 production | `wails` (CDP at 127.0.0.1:9241, via the app's own switch) | 99 / 9 / 0 | 331 | 0 | 0 | 99 | 3.1 / 3.8 | 0.57 s | **S-pass**, < 3.0% |
| Wails v3 production | `wails-uia` (variable set for 9241; nothing listens) | 99 / 9 / 0 | 331 | 0 | 0 | 99 | 3.6 / 4.4 | 0.56 s | **S-pass**, < 3.0% |
| Neutralinojs 6.11 release | `neutralino` (CDP at 127.0.0.1:9242, via the variable) | 99 / 9 / 0 | 331 | 0 | 0 | 99 | 3.0 / 3.8 | 0.41 s | **S-pass**, < 3.0% |
| Neutralinojs 6.11 release | `neutralino-uia` (no port) | 99 / 9 / 0 | 331 | 0 | 0 | 99 | 3.3 / 3.8 | 0.37 s | **S-pass**, < 3.0% |

This used `<variant> 9 --direct --fast --chaos 0.2 --seed 11` for each variant.
- **Dialogs.** Every variant met the same 331: 115 session warnings, 81 "Record not filled",
  27 "Unsigned report", 9 "No procedure found" and 99 "already exists" prompts in Save As. The
  1-round trials had already saved every report, so all 99 saves met the prompt (Tauri's runs
  met 91).
- **`wails-uia`** waits 4 s on each launch to confirm that nothing listens on 9241. That is why
  its login takes 6.4 s against 1.4 to 1.7 s for the others.
- **Cold start** is from launch to the sign-in window.

### JavaFX: real UIA, counter AutomationIds
Task 22 is CardioSys in **JavaFX (OpenJFX 25.0.5 on JDK 25)**: one source file using
`javafx.controls`, compiled to classes and started by `javaw` with the SDK on the module path
(there is no exe, since jpackage would need the separate jmods). The source and build line are
in [javafx/](javafx/README.md) and the adapter is [R/javafx.R](R/javafx.R).

What the robot meets:
- **JavaFX has its own UIA provider (WinAccessible).** Fields are `Edit`s named by their label,
  buttons are `Button`s, tabs are `TabItem`s, and the TableView is a `Table` (not a
  `DataGrid`). `cis_login_native()` and the Save As helpers work unchanged: FileChooser is the
  shell's common dialog. Every window, Alerts included, is a `GlassWndClass-GlassWindowClass-N`
  window of `javaw.exe`, with N counting up.
- **AutomationId is "JavaFX" plus a counter for the whole process (finding).** It is handed out
  when UIA first asks for a node, not in tree order: on the sign-in window the Window is
  JavaFX1, the User name field JavaFX2 and its label JavaFX4. `Node.setId()` has no effect on
  it. The same run of queries gives the same ids: the main window's Search button was JavaFX37
  at login and after the last Home, in the trial and in the 9-round run alike.
- **Every showing of a prompt gets new ids.** The adapter noted the button's id each time and
  tried the first showing's id as a selector (`automation_id = ..., control_type = "Button"`) on
  each later one. Over 214 prompts it found the button 0 times in 210 tries:

  | Prompt | Shown | Distinct button ids | Distinct windows | First id as selector |
  |---|---|---|---|---|
  | Session will expire / OK | 97 | 97 | 97 | 0 of 96 |
  | Record not filled / Yes | 81 | 81 | 81 | 0 of 80 |
  | Unsigned report / Yes | 27 | 27 | 27 | 0 of 26 |
  | No procedure found / OK | 9 | 9 | 9 | 0 of 8 |

  The session warning is one `Alert` object shown again each time, and it still got a new
  window and new ids on every showing. The adapter answers all prompts by Name + ControlType.
- **The desktop recorder would have kept these ids,** since it ranks AutomationId first. It now
  rejects `JavaFX` + digits (fixed-in-winrpa row 35). All 429 ids the run saw are flagged.
- **The tooltip is not a Name.** The graphic-only Home button has the tooltip "Home", but UIA
  gives it no Name and no HelpText, so the adapter takes the leftmost unnamed Button.

| Build | Variant | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Cold start | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| OpenJFX 25.0.5 on JDK 25 (classes, `javaw`) | `javafx` | 99 / 9 / 0 | 313 | 0 | 0 | 99 | 3.7 / 4.3 | 0.94 s | **S-pass**, < 3.0% |

This used `javafx 9 --direct --fast --chaos 0.2 --seed 11`.
- **Dialogs.** 97 session warnings, 81 "Record not filled", 27 "Unsigned report", 9 "No
  procedure found" and 99 "already exists" prompts in Save As (the 1-round trial had already
  saved every report).
- **Cold start** is from launch to the sign-in window; login took 2.5 s.
- **Ids per prompt** are written to `stress/out/javafx/javafx_ids.csv`.

### MFC Feature Pack: a ribbon without windows, a property grid without rows
Task 23 is CardioSys in **Visual C++ and MFC** (MFC in a DLL, `/MD /D_AFXDLL`, built with VS 2026
Community and its `VC.ATLMFC` component). It uses the Feature Pack controls of a 2010s MFC
line-of-business app: a `CMFCRibbonBar` (Home, Export PDF, Print), a `CMFCRibbonStatusBar`,
owner-draw `CMFCButton`s, `CMFCListCtrl` lists and a `CMFCPropertyGridCtrl` for each tab's
fields. The source and build line are in [mfc/](mfc/README.md), and the adapter is
[R/mfc.R](R/mfc.R).

What the robot meets:
- **Ribbon buttons have no window handles, but UIA still sees them.** MFC's ribbon answers MSAA
  for its elements, so Home and Export PDF are UIA Buttons with names. Their enabled state
  follows the app's `ON_UPDATE_COMMAND_UI` handlers: Home is off on the search page, and Export
  PDF is on only on the Reports tab. The adapter waits for them to be enabled and clicks them
  where UIA puts them.
- **The property grid is one empty element.** `CMFCPropertyGridCtrl` is a List named
  "PropertyList" with no children and no Value, Text or Grid pattern, so a tab's field names
  and values are not in UIA. The status bar's text is not there either.
- **So the record tabs are checked by OCR.** Every action goes through UIA. After each tab
  change, OCR of the grid alone (not the banner above it, which also holds the patient's name)
  must read the tab's group row and field names, and the patient's own values on Summary,
  Haemodynamics and Medications.
- **The owner-draw `CMFCButton`s are plain Buttons with names** to UIA, and the lists and tabs
  are the usual SysListView32 and SysTabControl32. The message boxes, Save As and the PDF are
  the Win32 build's shared code.
- **Building it.** The draft source called `CEdit::CreateEx(exstyle, style, rect, parent, id)`,
  which MFC does not have. Sunken edits are now `CWnd::CreateEx` on the `EDIT` class.

| Build | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | p95 step | Label words read | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| MFC 14 (VS 2026), x64, MFC in a DLL | 99 / 9 / 0 | 317 | 0 | 0 | 99 | 3.6 / 4.1 | 0.66 s (n = 801) | 1971 / 2178 | **S-pass**, < 3.0%; grid read-back by OCR |

This used `mfc 9 --direct --fast --chaos 0.2 --seed 11`.
- **Dialogs.** 101 session warnings, 81 "Record not filled", 27 "Unsigned report", 9 "No
  procedure found" and 99 "already exists" prompts in Save As (the 1-round trial had already
  saved every report).
- **Per step (median).** Search 0.16 s, open 0.33 s, a grid tab 0.19 to 0.20 s with its OCR
  check, Reports 0.31 s, export 0.57 s, home 0.19 s. Login took 1.2 s.
- **OCR.** 990 reads of the grid, p95 78 ms each.
- **Label words.** Windows OCR reads the "LVEF" label as "WEF" (99 misses, as through Remote
  Desktop) and "Medication 1" as "Medication I" (54). The values beside them were read and
  checked every time.

### twinBASIC: a VB6 form, windowless Labels read by OCR
Task 24 is CardioSys as a **VB6-style app built with twinBASIC** (BETA 1063, Community
edition), compiled headlessly to a 32-bit exe. The project is generated from text; the source,
the generator and the build line are in [twinbasic/](twinbasic/README.md), and the adapter is
[R/twinbasic.R](R/twinbasic.R).

What the robot meets:
- **The text is windowless.** Every Label and Shape is painted by the form and has no window,
  so UIA (through its MSAA/Win32 proxy for VB6 forms) does not see it: the captions, the
  results grid, the record page's tabs, the field names and values, and the status bar.
  UIA sees the `ThunderRT6TextBox` Edits (without names), the `ThunderRT6CommandButton`s, the
  `ThunderRT6ListBox` of documents and the menu bar.
- **So this is an F-pass.** The adapter drives the windowed controls through UIA and reads
  the Labels by OCR, clicking grid rows and tabs at the words OCR found. Every step is checked
  by what OCR reads back on the window, and each view's fixed labels are read by a fresh OCR
  pass. The Reports step also needs the report's ListItem in UIA.
- **The password box reads back as "".** UIA's Win32 proxy returns an empty string, not an
  error, for a password Edit of another process. `rpa_type(secret = TRUE)` took that as "not
  taken" and typed the password again over the one SetValue had put in. Ctrl+A selects nothing
  in this Edit (SetValue "abc", then Ctrl+A and typing "xyz", left "abcxyz"), so the password
  went in twice and the login failed (fixed-in-winrpa row 36).
- **A generator bug, not a winrpa one.** The first Export attempts left the Actions menu open
  and fired no event: every item had been built as an empty submenu (`WindowList = True`, see
  the twinBASIC README).

| Build | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | p95 step | Label words read | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| twinBASIC BETA 1063, win32 exe | 99 / 9 / 0 | 333 | 0 | 0 | 99 | 6.0 / 6.8 | 1.04 s (n = 801) | 2178 / 2178 | **S-pass and F-pass**, < 3.0% |

This used `twinbasic 9 --direct --fast --chaos 0.2 --seed 11`.
- **Dialogs.** 124 session warnings, 81 "Record not filled", 27 "Unsigned report", 9 "No
  procedure found" and 92 "already exists" prompts in Save As (the trial had already saved four
  reports, and the earlier rounds the rest).
- **OCR.** 2143 reads of the window, p95 80 ms each. Login took 1.6 s.
- **No step failed,** so the F-pass rule of a screenshot and OCR dump per failure was not
  needed in this run. The trial before the menu fix left one for each failed Export attempt,
  and the screenshots showed the submenu arrows.

### Access: bound forms in the free runtime, a tab control without tabs
Task 25 is CardioSys as a **Microsoft Access database application**: pop-up sign-in and
loading forms, a Home form with a list box, a record form bound to the table with a tab
control, VBA `MsgBox` prompts, a report written to PDF by `DoCmd.OutputTo` and a
`GetSaveFileNameW` Save As. It runs in the free **Microsoft 365 Access Runtime** (64-bit,
Click-to-Run, beside Office Home & Student). The runtime has no Design view, so the database is
generated: ADOX makes the table, and the forms, report and macro are written as Access's text
format and loaded with `Application.LoadFromText`. The generator and the install notes are in
[access/](access/README.md), and the adapter is [R/access.R](R/access.R).

What the robot meets:
- **Text boxes refuse UIA SetValue,** and UIA SetFocus does not move Access's own focus. The
  adapter clicks the box, types, and reads the text back through UIA.
- **A typed value is committed only when the focus leaves the box,** and the VBA reads the
  control. An Invoke on Log in or Search would run the code with the old value, so those
  buttons are clicked with the mouse.
- **A control's name changes with the focus.** The focused control is named
  `Detail Section, Procedure no.` and the unfocused one `Procedure no.` (list rows always carry
  the prefix). The first trial missed the search box after Home for that reason; the adapter
  now matches the name with or without the prefix.
- **The tab control has no TabItems.** UIA sees one Tab whose Value is the current page's
  caption; it refuses SetValue, and only the current page is in the tree. The adapter reads the
  tab strip by OCR, clicks the caption where OCR found it, and checks the Tab's Value and the
  new page.
- **The field values are in UIA,** but each page is still read back by OCR (field names and
  the patient's own values), because OCR is the channel that proves the page is on screen. OCR
  reads the screen: with Access behind another window it read that window, so the adapter
  brings Access to the front after sign-in.
- **Ctrl+A selects every record,** not the box's text; the adapter clears a box with End and
  Shift+Home.
- **Access shows a "Printing" `#32770`** (Cancel only) while it writes the PDF. It closes by
  itself, so the runner no longer counts it as an unknown dialog.

| Build | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | p95 step | Label words read | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| Access Runtime (M365, x64), .accdb | 99 / 9 / 0 | 322 | 1 | 0 | 99 | 9.1 / 10.1 | 1.34 s (n = 802) | 1980 / 2178 | **S-pass and F-pass**, < 3.0% |

This used `access 9 --direct --fast --chaos 0.2 --seed 11 --answer-no-once`.
- **Dialogs.** 116 session warnings, 82 "Record not filled" (one answered No, then the step
  was repeated: the one retried step), 27 "Unsigned report", 9 "No procedure found" and 88
  "already exists" prompts in Save As (the trial had already saved three reports).
- **Per step (median).** Search 0.98 s, open 0.94 s, a field tab 0.58 to 0.59 s with its OCR
  check, Reports 1.02 s, export 1.11 s, home 0.83 s. Login took 1.5 s. Steps are slower than in
  the compiled builds because every typed field is a mouse click plus keys.
- **OCR.** 693 reads, p95 39 ms each.
- **Label words.** "Medication 1" reads as "Medication I" (99 misses); the values beside it
  were read and checked every time.
- **The retried step left its evidence:** a screenshot, the OCR lines and a UIA dump.

### Kivy: OpenGL in one SDL2 window, the second pixels-only build
Task 26 is CardioSys in **Kivy 2.3.2** (Python 3.14, SDL2 window, OpenGL through glew). It is
the second toolkit that gives UIA nothing, after Dear PyGui, and it checks that the pixel adapter
carries over. The app is one file, [kivy/cardiosys_kivy.py](kivy/cardiosys_kivy.py); install and
run notes are in [kivy/README.md](kivy/README.md). The adapter is [R/dearpygui.R](R/dearpygui.R)
called with `app = "kivy"`.

What the robot meets:
- **UIA sees the window frame and nothing else.** The tree is the `SDL_app` Window, its TitleBar,
  the system menu and the Minimize/Maximize/Close buttons. Every label, field, grid row, tab and
  popup is drawn by OpenGL. So this is an F-pass, as for Dear PyGui.
- **What carried over unchanged.** OCR to find and read text, the Home icon found by image
  template, clicks at the words OCR found, popups found by their text, and every step checked by
  a fresh read of the screen. Kivy's fields show hint text ("CP-YYYY-NNNN") when empty, which
  OCR reads like any other word; the adapter types and then reads the value back by copying it.
- **SDL2 ignores Ctrl chords sent as virtual keys.** Typing (Unicode `VK_PACKET`) worked, but
  Ctrl+A and Ctrl+C did nothing, so the read-back of the user name came back empty and the
  first trial stopped at login. SDL2 reads the hardware scan code; with
  `rpa_key_chord(use_scancode = TRUE)` both work. GLFW (Dear PyGui) takes either, so the adapter
  sends scan codes for Kivy only.
- **Windows OCR drops low-contrast button text.** A Kivy popup's buttons are white text on grey.
  When a read also holds brighter text (the whole window, or a band with the prompt in it), OCR
  returns the prompt and no "Yes"/"No"/"OK". A 50 px strip with only the button row reads them
  every time. When the full read finds no button, the adapter now reads strips below the
  prompt's last line, inside the popup's columns. For Dear PyGui nothing changes unless its full
  read misses a button.
- **The prompt wraps mid-phrase.** The popup is 380 dp wide, so "CP-2026-0001_cath_report.pdf
  already exists. Replace it?" breaks between "already" and "exists". For Kivy the prompt is
  found by "already" alone.
- **A popup opens beside page text on the same line.** The first 9-round run failed in round 7:
  the "already exists" popup for CP-2026-0005 sat level with "Report status" and a document
  name, the adapter's 380 px reach to the left of "already" took them in, the strips then
  started left of the popup, and OCR lost "Yes"/"No" again. The unanswered popup blocked the
  window, and that row and the rest of the run failed (69 / 6 / 33, still 0 log mismatches).
  For Kivy the popup's text now starts at the leftmost word joined to "already" on its line
  (gaps under 40 px). Checked offline on the round-7 screenshot and an earlier trial's, then the run below was
  started again from the beginning.

| Build | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | p95 step | Label words read | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| Kivy 2.3.2, Python 3.14, SDL2 + OpenGL | 99 / 9 / 0 | 364 | 1 | 0 | 99 | 19.3 / 22.4 | 2.56 s (n = 801) | 2376 / 2376 | **F-pass**, < 3.0% |

This used `kivy 9 --direct --fast --chaos 0.3 --seed 21 --answer-no-once`, the Dear PyGui
settings.
- **Dialogs.** 147 session warnings, 82 "Record not filled" (one answered No on purpose, which is
  the one retried step), 27 "Unsigned report", 9 "No procedure found" and 99 "already exists"
  prompts in the Save dialog. One "Unsigned report" text arrived with a page word in front
  ("iations Unsigned report. ..."); it was still recognised and answered Yes.
- **OCR.** 4623 reads, p95 101 ms each. Login took 6.5 s.
- **Per step.** Home, Open and the tabs other than Reports have a median of 1.2 to 1.3 s. Search
  (p95 2.5 s), export (3.1 s) and the Reports tab (3.1 s, which answers up to two popups) are over
  the survey's 2 s. Rows take about 19 s against Dear PyGui's 16.5 s; this run did not
  measure where the difference goes.
- **Evidence on failure.** During these runs a failed step left the window screenshot and a UIA
  dump, which for Kivy holds only the title bar, but no OCR dump: the shared adapter had never
  set the `on_fail` hook the canvas, CefSharp and twinBASIC adapters use. It now does, so every
  failed attempt also leaves `*_attempt_N_*.bmp` and `*_ocr.txt` with what OCR read. Checked
  with a step made to fail on Kivy (two attempts, two dumps of 17 OCR lines) and in the Dear
  PyGui rerun below (the deliberate No left one).
- **Dear PyGui after these changes.** Its 9-round run was repeated on the changed adapter and
  passed (second row of the Dear PyGui table above).

### Remote Desktop: mstsc to xrdp in WSL, pixels only
Task 27 runs two CardioSys builds inside an **xrdp** session (Xfce, xorgxrdp) in the WSL Ubuntu
distro: the Electron app's Linux build (`electron --no-sandbox --disable-gpu`) and the Tkinter app
(python3-tk). The runner drives them through **mstsc** (`mstsc /v:localhost:3390 /w:1440 /h:900`;
xrdp listens on 127.0.0.1:3390 only). Setup, the per-session steps and what you must type
yourself are in [rdp/README.md](rdp/README.md). The adapter is [R/rdp.R](R/rdp.R), run as
`rdp-electron` and `rdp-tk`.

What the robot meets:
- **One window, no elements, no process.** UIA sees a `TscShellContainerClass` window with the
  RDP client's own chrome and nothing of the app. No app process exists on Windows. Before this
  task a selector search there gave "no match", or a chain of timeouts for `rpa_wait_find()`.
- **X-pass.** winrpa now names the case: `rpa_find()` and `rpa_wait_find()` under a remote-desktop
  client (mstsc, msrdc, Citrix, VM consoles, VNC) stop with class `winrpa_remote_session`,
  "remote session: pixels only", naming the client (fix 37 below). In both runs `rpa_wait_find()`
  stopped after 1.09 to 1.10 s and `rpa_find()` after 0.04 s (`xpass.csv`).
- **F-pass, from pixels.** Text is read by OCR of the mstsc window, clicks go to points OCR
  found, keys go as scan codes (mstsc forwards key events by scan code), and every step is checked by a fresh read. The in-page modal (Electron), Tk's and
  GTK's message boxes and Tk's "already exists" prompt are all answered by OCR.
- **The session clipboard stopped working.** xrdp's clipboard channel worked at the first login,
  then stuck both ways: Ctrl+V pasted a stale value and Ctrl+C never reached Windows, while
  `xrdp-chansrv` kept running and logged nothing. So the typed-value read-back is OCR of the
  field. OCR reads `1`, `l`, `I` and `|` alike ("cardio1" came back as "cardiol" and
  "cardioll"), so the read-back folds those and `O`/`0` before comparing. The adapter tests the
  clipboard at sign-in and stops asking it at the first empty copy; both runs used OCR all run.
- **OCR and selected tabs.** Tk's selected tab read as "(Haemodynamic", and Electron draws the
  selected tab white on blue, which OCR skips. The tab row is now found where at least two tab
  names line up, and names match on their stem with a letter boundary on the left only.
- **Menus and hint text.** Tk's "Actions" menu item "Export PDF..." also appears in the Reports
  tab's hint ("Use Actions > Export PDF..."). The adapter waits for the item inside the menu's
  area under "Actions", and saves a screenshot if it never shows.
- **A prompt's title comes first.** OCR of a Tk message box reads its title and icon before the
  text ("o No procedure found..."), so the not-found prompt was answered but the row was not
  marked not found. The prompt text now starts at its phrase.
- **Electron on Linux asks no overwrite question.** GTK's Save dialog only confirms an
  overwrite when the app sets `showOverwriteConfirmation`, which this app does not; the Tk build
  asks every time (99 prompts below).
- **Disturbances.** Every 6 rows from row 3, mstsc is minimised just after the Haemodynamics tab
  click: a minimised RDP window stops drawing, so the step's check restores it and waits for a
  paint. Every 6 rows from row 6, mstsc is restored to 800x600 before the search: mstsc draws the
  1440x900 session 1:1, so most of it is behind scroll bars until the adapter maximises again.
  The spec also asks for a change of session resolution mid-run, which cannot be done here:
  xrdp's output has one mode (`xrandr --fb` fails with BadMatch) and command-line mstsc sends no
  dynamic resize. A reconnect at another size would need your password.
- **Dropped session.** Not seen in these runs. A drop shows as mstsc's own `#32770` dialog, which
  the runner's dialog guard refuses to answer, so the run would stop and name it.

| Build | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | p95 step | Label words read | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| Tk 8.6 (python3-tk) in xrdp, via mstsc | 99 / 9 / 0 | 307 | 0 | 0 | 99 | 17.2 / 19.6 | 3.36 s (n = 801) | 2574 / 2574 | **X-pass + F-pass**, < 3.0% |
| Electron (Linux build) in xrdp, via mstsc | 99 / 9 / 0 | 215 | 0 | 0 | 99 | 16.4 / 19.4 | 2.79 s (n = 801) | 2871 / 2970 | **X-pass + F-pass**, < 3.0% |

Both used `9 --chaos 0.2 --seed 27`, with the mstsc session the user had logged in to.
- **Dialogs.** Tk: 91 session warnings, 81 "Record not filled", 27 "Unsigned report", 9 "No
  procedure found" and 99 "already exists". Electron: 98 session warnings, 81 "Record not
  filled", 27 "Unsigned report" and 9 "No procedure found".
- **Disturbances.** 18 minimises and 18 shrinks in each run, all healed. The window came back in
  at most 0.39 s; a minimised step took a median 0.65 s more, and a shrunk search a median
  3.5 s (Tk) and 3.2 s (Electron) in all.
- **OCR.** 7765 (Tk) and 7178 (Electron) reads, p95 112 and 111 ms. Login took 42.8 and 42.0 s,
  most of it waiting for the app to draw in the session.
- **Per step (median).** Search 3.2 s (Tk) and 2.7 s (Electron): it is typed key by key and read
  back by OCR. Open, the tabs and export are 0.9 to 1.0 s; home 0.7 and 0.5 s.
- **Label words.** Electron's "LVEF" label is read as "WEF" every time (99 misses); the value
  next to it is still read and checked.

### VNC: TigerVNC viewer, noVNC and Guacamole to Xtigervnc in WSL
Task 28 runs the Tkinter and Electron builds of CardioSys in a **TigerVNC** X server (`Xtigervnc :5`,
1280x800, VncAuth) in the WSL Ubuntu distro, and reaches it through three clients: the
**TigerVNC viewer** (`vncviewer64-1.16.2.exe`), **noVNC** 1.6 with websockify in Chrome, and
**Apache Guacamole** 1.6.0 (guacd and the web app in Docker Engine in the distro) in Chrome.
Everything listens on 127.0.0.1 only. Setup, ports and the generated password are in
[vnc/README.md](vnc/README.md). The adapter is task 27's [R/rdp.R](R/rdp.R), run as `vnc-tk`,
`novnc-tk`, `guac-tk`, `vnc-electron`, `novnc-electron` and `guac-electron`.

What the robot meets:
- **The viewer: one window, pixels only.** As under mstsc, UIA sees the viewer's window and
  nothing of the app. **X-pass**: `rpa_wait_find()` stopped with `winrpa_remote_session` after
  1.06 s (Tk run) and 1.04 s (Electron run), and `rpa_find()` after 0.02 s in both. Two fixes were needed for that (38 and 39 below): the
  viewer was listed by its 8.3 name, and a short timeout could end before the client check.
- **noVNC and Guacamole: a web page with a canvas.** Over CDP the page has a DOM, but the
  session is drawn into canvases and none of the app's text is in it (noVNC 198 elements,
  41 inputs, 1 canvas of 1280x800; Guacamole 123 elements, 15 inputs, 2 canvases; the same
  with either build). winrpa does not know such a page is a remote session: a selector search
  there gave a plain "Timed out" after 5.02 to 5.11 s (`rpa_wait_find()`) or "no match" after
  0.01 to 0.03 s (`rpa_find()`), not the classed error. So only the F-pass applies to these
  two.
- **Sign-in over CDP, then pixels.** The runner types the password into the page's own input
  (`rpa_web_type(secret = TRUE)`), reads back its length only, and watches the client's status
  line. After that every step is OCR of the page area, clicks at points OCR found, and scan-code
  keys, as through mstsc.
- **Guacamole's first Login click often sends nothing.** With both fields filled and the
  button enabled and on top, the first click on Login sent no request in most sign-ins, and
  focus stayed in the password field. On a just-started container a probe saw no request 30 s
  after the click. Enter in the password field sends the same form. The adapter clicks, checks
  for the sign-in request for up to 2 s, presses Enter, and so on for 4 tries. In one Electron
  trial a click, Enter and a click all failed (the runner then stopped after 3 tries); in the
  9-round runs Enter on the second try sent it. Why the click is lost was not found.
- **noVNC's password dialog can stay half drawn.** Two starts (a Tk run and an Electron trial)
  timed out waiting for the dialog, also after a page reload: the DOM had it open, but its
  fade-in had not finished (the Send button still hidden, noVNC's transition layer on top).
  The Electron start also logged `document.visibilityState` "hidden" (the Tk one came before
  that check). Covering Chrome's window with another window reproduces it: Chrome marks a
  covered page hidden and the fade-in stops until it is shown. Chrome is now started with
  `--disable-backgrounding-occluded-windows`, which keeps the page visible under a cover; with
  it the dialog opened in that test and in the Electron 9-round noVNC run (the Tk one ran
  before the flag).
- **GTK's Save dialog and an existing file.** The Electron build's Save dialog lists the
  folder's files that match the typed name under its Name box. A 9-round Guacamole run started
  with a trial's reports in the folder: row 1 saved, then 9 of the next 10 found rows failed,
  the dialog still open after Enter (a failed row's screenshot shows the list open). A second
  Enter, after reading the name back, failed in 10 of 11 rows. With no file of that name (the
  trials) Enter saved every time. So for the Electron build the runner now removes its own
  earlier copy of the row's report before the dialog opens; a 1-round run with all 11 old
  reports in the folder then saved 11 of 11, and the 9-round runs below have no failed row.
- **Guacamole scales the session to its page.** In a maximised window it drew 1280x800 at 1.18
  and OCR missed the Search button. Its window is opened with a page area of the session's size,
  never maximised, and the run stops unless Guacamole's scale reads back as 1.
- **Check a prompt's own text.** Tk's "already exists" prompt is answered only if it names this
  row's report. A noVNC run checked for "cath" anywhere on screen; OCR read the prompt's name
  as "CP-2026-0005 cat h_report.pdf", and the "cath" it had matched before came from the Save
  dialog behind the prompt. The check refused the prompt, and 3 rows failed. Worse, a read
  during the failed row's cleanup matched the dialog's "cath" and clicked Yes, so the app saved
  2 reports the runner had marked failed (the 2 log mismatches). The check now compares the
  row's file name with the prompt's text before "already exists", ignoring spaces, underscores
  and quotes. It accepts all 91 prompts of that run, including the 3 it had refused.
- **The session clipboard stops answering.** `vncconfig` carries the clipboard. The sign-in
  step found it working through the viewer and Guacamole. In the Tk runs it stopped answering
  at row 7 (CP-2026-0014, viewer) and row 1 (Guacamole); in the Electron runs at row 3
  (CP-2026-0003, viewer), and through Guacamole it worked all run. Through noVNC it gave
  nothing at sign-in in either run. Typed values were read back by OCR from there on.
- **OCR through the viewer.** At scale 2 OCR missed the Yes button of Tk's "already exists"
  prompt and the end of a long path, and read the caret after `cardio1` as one more `1`. The
  adapter reads once more at scale 1 when a button or value is not seen, and accepts one bar
  at the end of a typed value.
- **Disturbances.** Row 6k+3: the client window is minimised right after the Haemodynamics tab
  click. Row 6k: it is restored to its small start size, which shows only part of the session,
  and the next step must maximise it again. Guacamole skips the shrink: its window is never
  maximised.
- **Dropped session.** Not seen. A refused password or a closed connection shows in the web
  client's status line, which the runner watches during sign-in.

| Client | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | p95 step | Label words read | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| TigerVNC viewer 1.16.2 | 99 / 9 / 0 | 328 | 0 | 0 | 99 | 53.8 / 71.0 | 7.16 s (n = 801) | 2574 / 2574 | **X-pass + F-pass**, < 3.0% |
| noVNC 1.6 in Chrome | 99 / 9 / 0 | 328 | 0 | 0 | 99 | 46.6 / 57.8 | 6.45 s (n = 801) | 2574 / 2574 | **F-pass**, < 3.0% |
| Guacamole 1.6.0 in Chrome | 99 / 9 / 0 | 328 | 0 | 0 | 99 | 16.5 / 18.9 | 2.44 s (n = 801) | 2574 / 2574 | **F-pass**, < 3.0% |
| Electron: TigerVNC viewer 1.16.2 | 99 / 9 / 0 | 206 | 1 | 0 | 99 | 50.0 / 62.3 | 7.18 s (n = 801) | 2871 / 2970 | **X-pass + F-pass**, < 3.0% |
| Electron: noVNC 1.6 in Chrome | 99 / 9 / 0 | 205 | 1 | 0 | 99 | 43.4 / 61.4 | 6.30 s (n = 801) | 2871 / 2970 | **F-pass**, < 3.0% |
| Electron: Guacamole 1.6.0 in Chrome | 99 / 9 / 0 | 206 | 0 | 0 | 99 | 14.1 / 17.9 | 2.15 s (n = 801) | 2871 / 2970 | **F-pass**, < 3.0% |

The first three rows are the Tk build, the last three the Electron build. All used
`9 --chaos 0.2 --seed 28`.
- **Dialogs.** Each Tk run: 112 session warnings, 81 "Record not filled", 27 "Unsigned report",
  9 "No procedure found" and 99 "already exists". Each Electron run: 88 or 89 session
  warnings, 81 "Record not filled", 27 "Unsigned report" and 9 "No procedure found"; its GTK
  Save dialog does not ask before replacing a file.
- **Retried steps (Electron).** One search each through the viewer (round 5, CP-2026-0005) and
  noVNC (round 9, CP-2026-0002) timed out on its first attempt and passed on the second. The
  check wants the procedure number read twice, in the box and in the result row. Both
  screenshots show the result row; the viewer's OCR dump read the box as "cp-2026-00051",
  while the noVNC dump read the number in both places, so why that check failed was not
  found. Neither row had a disturbance.
- **Label words (Electron).** The "LVEF" label was missed in all 99 rows of each run, as in the
  earlier Electron runs; the value next to it is still read and checked.
- **Disturbances.** Viewer: 18 minimises (back in 0.33 to 0.37 s, the step 1.1 to 3.5 s in
  all) and 18 shrinks to 916x639 (back in 0.31 to 0.32 s, the step 4.3 to 7.8 s).
  noVNC: 18 minimises (back in 0.33 to 0.40 s, the step 1.1 to 3.1 s) and 18 shrinks to
  1000x700 (back in 0.31 to 0.32 s, the step 4.4 to 8.5 s). Guacamole: 18 minimises (back
  in 0.33 to 0.36 s, the step 0.60 to 1.24 s). Electron: viewer 18 minimises (back in 0.33
  to 0.39 s, the step 1.2 to 3.3 s) and 18 shrinks to 916x639 (back in 0.31 to 0.32 s, the
  step 5.2 to 8.5 s); noVNC 18 minimises (back in 0.34 to 0.40 s, the step 1.1 to 3.5 s) and
  18 shrinks to 1000x700 (back in 0.31 to 0.33 s, the step 4.3 to 10.5 s); Guacamole 18
  minimises (back in 0.33 to 0.39 s, the step 0.59 to 1.21 s).
- **OCR.** Tk: viewer 7192 reads, p95 569 ms; noVNC 7230 reads, p95 491 ms; Guacamole 7370
  reads, p95 107 ms. Electron: viewer 6667, p95 519 ms; noVNC 6642, p95 487 ms; Guacamole
  6576, p95 95 ms. Sign-in to the app's home screen took 10.6, 22.0 and 18.0 s (Tk: viewer,
  noVNC, Guacamole) and 12.7, 23.4 and 18.7 s (Electron).
- **Per step (median), Tk.** Guacamole: search 2.2 s, open 1.1 s, each tab 1.1 s, export
  1.0 s, home 0.9 s. noVNC: search 4.8 s, each tab 4.1 s, export 3.4 s, open 3.2 s, home
  2.7 s. The viewer run's step file was overwritten by a later one-row check, so only its
  per-row times are kept.
- **Per step (median), Electron.** Guacamole: search 1.9 s, open, each tab and export 0.9 s,
  home 0.5 s. noVNC: search 4.9 s, each tab 4.1 s, open 3.1 s, export 2.5 s, home 2.0 s.
  Viewer: search 5.5 s, each tab 4.6 s, open 3.5 s, export 2.6 s, home 2.3 s.

### 3270 green screen: s3270 over pipes and wc3270 in a console
Task 30 runs CardioSys as a mainframe-style **TN3270 host** ([tn3270/cardiosys_3270.py](tn3270/cardiosys_3270.py),
Python standard library only, 127.0.0.1:3270) and reaches it through two emulators of x3270
4.5ga6: **s3270**, the scripting emulator, driven from R over its stdin and stdout (no script
or HTTP port), and **wc3270**, the Windows console emulator, read through the console's UIA
TextPattern and typed into with the real keyboard. Details are in [tn3270/README.md](tn3270/README.md);
the adapter is [R/tn3270.R](R/tn3270.R), run as `tn3270-s3270` and `tn3270-wc3270`.

What the robot meets:
- **A screen buffer, not controls.** The screen is 24x80 cells of protected labels and
  unprotected input fields. The robot finds an input field as the first one after its label,
  moves the cursor there, erases to end of field, types, and reads the field back before it
  presses an AID key (Enter, PF keys). The password field is non-display: only the cursor
  position after typing is checked, and on wc3270 that the password is not on the screen.
- **A locked keyboard.** After every AID key the keyboard stays locked until the host writes
  back (2-6 s for the sign-in splash). s3270 waits with `Wait(n,Unlock)`; through wc3270 the
  robot watches the `X` in the status line (OIA).
- **wc3270: one run of console text.** The console's `Text Area` returns 27 rows of 80: the
  menu bar, a blank row, the 24 screen rows and the OIA, which shows the cursor as `rrr/ccc`.
  Fields are reached with Tab, checked against the cursor in the OIA. Before every key the
  robot checks that UIA reports the focus in the console, and stops if not.
- **Warnings are boxes drawn on the screen** (rows 17-21), answered with Y/N in a one-character
  reply field and Enter, or Enter alone.
- **X-pass (s3270).** Killing the host or s3270 after the second row stopped the run 0.93 to
  0.99 s later with `cis_tn3270_disconnected` or `cis_tn3270_emulator_gone`, both also
  `cis_session_lost` (3 runs). The first try went on to fail every later row; the second took
  11 s, because `cis_until` treated the error raised inside a step's check as "not yet". The
  runner now stops the run on `cis_session_lost`, `cis_until` passes it straight up, and
  `RUN ABORTED` prints the error's class.
- **X-pass (wc3270).** wc3270 exits when the host is killed (0.29 s later, with no input), so
  the adapter then tries one connection to the host to name the cause. Killing the host after
  the second row stopped the run 2.67 and 2.56 s later with `cis_tn3270_disconnected`. Two
  earlier runs took 8.7 and 6.2 s, because each retry of the step tried the connection again;
  the first answer is now kept.
- **Adapter bugs found on the way (wc3270).** The screen was read one row out (the blank row
  under the menu bar), and `formatC(width = -80)` padded the console's 80-character rows to
  85-88, which shifted every position after the first row; the file-name read-back failed while
  the field showed the right path. Row padding is now `substr()`.
- **MVS/CE: not run.** The `mainframed767/mvsce` image (Hercules) exited at start with
  `Illegal instruction (core dumped)` in Docker Engine in WSL, as does `hercules --version`. The
  kernel log puts the fault in `libhercu.so` at `vpbroadcastq %rax,%xmm0`, an AVX-512
  instruction; this CPU has no AVX-512. The TSO sign-in was not tried. TK4- was not used: its
  download host did not resolve.

| Emulator | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | Screen reads | Field / record read-backs | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| s3270 (pipes, screen buffer) | 99 / 9 / 0 | 316 | 0 | 0 | 99 | 2.6 / 3.4 | 5227 | 507 / 594 | **S-pass + X-pass**, < 3.0% |
| wc3270 (console TextPattern, keyboard) | 99 / 9 / 0 | 316 | 0 | 0 | 99 | 6.9 / 11.1 | 11806 | 507 / 594 | **S-pass + X-pass**, < 3.0% |

Both used `9 --direct --chaos 0.2 --seed 30`. Dialogs in each: 108 session warnings, 81
"Record not filled", 27 "Unsigned report", 9 "No procedure found" and 91 "already exists".
Sign-in took 5.5 s (s3270) and 7.4 s (wc3270), including the splash.

### GTK 3 and GTK 4 through MSYS2: two more pixels-only builds
Task 31 is CardioSys in **GTK 3.24.52** and **GTK 4.24.2** from MSYS2 UCRT64 (Python 3.14.11,
PyGObject 3.58.2): one file, [gtk/cardiosys_gtk.py](gtk/cardiosys_gtk.py), run with `--gtk 3` or
`--gtk 4`. Install and run notes are in [gtk/README.md](gtk/README.md); the adapter is
[R/gtk.R](R/gtk.R), run as `gtk3` and `gtk4`.

What the robot meets:
- **No UIA inside either window.** GTK 3's ATK has no Windows bridge, and MSYS2 builds GTK 4
  with AccessKit off (`libgtk-4-1.dll` says "accesskit - Disabled during GTK build"). GTK 3 shows
  a native title bar and nothing inside it; GTK 4 draws its own title bar and UIA sees nothing
  below the window at all. So both are driven like Kivy: OCR to find and read text, the Home
  icon by image template, clicks at words OCR found, keys for typing, and every value read back.
- **GTK 4's window rectangle includes its shadow.** The visible frame starts 14 px in from the
  left and right, 12 below the top and 17 above the bottom; OCR of the whole rectangle would
  read whatever is behind. The adapter reads only the frame.
- **Warnings are separate top-level windows of the same process.** GTK 3's `MessageDialog` is
  captioned "CardioSys" (like the main window's title, so it is matched exactly); GTK 4's
  `AlertDialog` is captioned ".". Their text and buttons are read by OCR of the dialog's own
  rectangle. Save As is the Windows shell dialog in both and is driven through UIA.
- **GTK 3: a tab that stopped answering.** The first 9-round GTK 3 run failed one row (98 / 9 /
  1, 0 log mismatches): after "Record not filled" was answered No, clicking Reports again did
  nothing, three times. The app had held the tab change by stopping GtkNotebook's `switch-page`
  signal, and after that the notebook did not emit `switch-page` for that tab again. The app now
  lets the switch finish and goes back to Medications before it asks. This was the test app's
  bug, not winrpa's.
- **GTK 4: the app ran out of GDI objects.** The first 9-round GTK 4 run stopped in round 5
  (45 / 4 / 59): the app printed `_create_dc_and_bitmap:CreateCompatibleDC` and a GSK assertion,
  and its process was gone. `GetGuiResources` showed about 80 GDI objects kept for each warning
  window shown (the same with the cairo and GL renderers), against Windows' limit of 10,000 per
  process; a probe that only opened warnings reached 9,962 and ended in a segmentation fault.
  The CSS rule `window.csd { transition: none; }` stopped it (0 per warning in the probe; the
  shadow is still drawn). In the run below the count peaked at 255 and ended at 104. Why the transition
  keeps the objects was not investigated. An unattended GTK 4 app on Windows with many dialogs
  may need the same rule.
- **A crashed app made every later row fail fast, with no evidence.** After the GTK 4 app died,
  each row still tried every step and failed it in about a second ("Element is no longer valid").
  The adapter now checks the app's process when its window cannot be read and, if it is gone,
  raises `cis_gtk_app_gone`, a `cis_session_lost`, which stops the run as the 3270 adapter does.
  Stopping the app during a 4-row run ended the run 2.7 s later with "the GTK 4 app (pid ...)
  has exited". A failed attempt now keeps its OCR dump even when the window cannot be read.
- **A not-found row could end before its prompt was answered.** The adapter marked the row "not
  found" as soon as OCR read "No procedure found", before it had found the OK button. In a GTK 3
  run that happened in 4 of 9 rounds: the next row answered the prompt in three,
  and the last stayed open when the run ended. The row results were right. The mark now stands
  only once OK is clicked.

| Build | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | p95 step | Label words read | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| GTK 3.24.52, MessageDialog | 99 / 9 / 0 | 357 | 1 | 0 | 99 | 8.7 / 13.7 | 1.30 s (n = 801) | 2079 / 2376 | **F-pass + S-pass**, < 3.0% |
| GTK 4.24.2, AlertDialog | 99 / 9 / 0 | 351 | 1 | 0 | 99 | 9.4 / 13.5 | 1.50 s (n = 801) | 2277 / 2376 | **F-pass + S-pass**, < 3.0% |

Both used `9 --direct --fast --chaos 0.3 --seed 21 --answer-no-once`, the Kivy and Dear PyGui
settings. Both were run again from the start after the last adapter change.
- **Dialogs.** GTK 3: 151 session warnings, 82 "Record not filled" (one answered No on purpose,
  the one retried step), 27 "Unsigned report", 9 "No procedure found" and 88 "already exists"
  prompts in Save As. GTK 4: 145, 82, 27, 9 and 88. In GTK 3, OCR read three prompts slightly
  wrong ("CP-2026•9999", a comma or nothing for a full stop); they were still recognised.
- **OCR.** About 2,590 reads per run, p95 125 ms (GTK 3) and 101 ms (GTK 4). Sign-in took 4.1 s
  and 5.6 s. The label count missed "Sex" on every record page in both builds and "Export PDF" on
  GTK 3's; no step failed because of it.
- **Rows** take 8.7 and 9.4 s, about half Kivy's 19.3 s; this run did not measure where the
  difference goes.

### E1: display scaling at 100, 125, 150 and 175%
E1 asks whether winrpa still clicks the right place when Windows scales the display, with winrpa
itself run as each kind of DPI client and the target manifested unaware, system aware or
per-monitor v2. The tools, the probe matrix and its numbers are in
[dpi/README.md](dpi/README.md). The display is one 1920×1080 monitor, and it offers 100–175%,
so 175% stands in for 200%.

**Probe matrix, 2,100 clicks.** Four robot modes × three probe builds × five click methods × five
buttons at each scale, plus a phase where the scale changes while the probes are open.
- No click landed on the wrong control.
- The largest error was 2.5 physical px for UIA, coordinate and posted clicks, and 10.6 px for OCR clicks.
- Image templates matched only at the scale they were captured at (95/420); the misses timed
  out within 3 s.
- Two winrpa bugs showed up only in an unaware robot (fixes 40 and 41 below).

**CardioSys, 9 rounds × 12 procedures per build.** Six builds ran at each scale with winrpa in
its default per-monitor v2 mode: win32, win32-50k-x86 (an unaware build), wpf, qt, electron and
dearpygui (unaware; Windows stretches its bitmap). The first run, before any E1 fix:

| | 100% | 125% | 150% | 175% |
|---|---|---|---|---|
| win32, win32-50k-x86, qt, electron | S-pass | S-pass | S-pass | S-pass |
| wpf | S-pass | S-pass | S-pass | 0 ok, 99 failed |
| dearpygui | S-pass | 27 ok, 72 failed | run aborted at sign-in | run aborted at launch |

After the fixes, on one winrpa build. Every run is 9 rounds × 12 procedures: 99 rows ok, the 9
searches for CP-2026-9999 not found as they should be, 0 failed, 0 log mismatches, 99 valid PDFs.
The times are mean seconds per procedure.

| | 100% | 125% | 150% | 175% |
|---|---|---|---|---|
| win32 | S-pass, 5.0 s | not re-run | not re-run | S-pass, 5.1 s |
| win32-50k-x86 | S-pass, 5.1 s | not re-run | not re-run | S-pass, 5.3 s |
| wpf | S-pass, 5.2 s | not re-run | not re-run | S-pass, 13.6 s |
| qt | S-pass, 4.6 s | not re-run | not re-run | S-pass, 5.0 s |
| electron | S-pass, 6.3 s | not re-run | not re-run | S-pass, 6.4 s |
| dearpygui | S-pass, 17.7 s | S-pass, 18.3 s | S-pass, 41.9 s | S-pass, 36.9 s |

What broke, and why:
- **WPF at 175%: a window taller than the screen.** The main window is 1000×680 DIPs, about
  1190 physical px tall at 175% on a 1080-px screen. Centred, its menu bar was above the top edge:
  the UIA dump puts the Actions menu at y −26 to −8. winrpa's mouse input clamps a point to the
  screen, so the click meant for Actions went to the screen's top edge, and "Export PDF..." never
  appeared, in all 99 rows. winrpa now refuses a mouse click on an element wholly off the screen,
  with `winrpa_click_offscreen` naming both rectangles (fix 43), and clicks the visible part of
  one that is partly off. The WPF
  adapter maximizes a main window that does not fit (`cis_fit_to_screen()` in
  [R/common.R](R/common.R)).
- **Launching from Explorer at 175%.** The launch folder's file list is virtualized: only the
  shortcuts scrolled into view are in the UIA tree, so the Dear PyGui shortcut was not found
  (the 175% abort). `rpa_find_item()` now realizes it. With the Details pane open, the realized
  row was wider than the visible list, so the centre of its rectangle lay on the list's scroll
  bar. `rpa_click()` now hit-tests its click point and moves it into the part of the target
  that its containers show (fix 44).
- **Dear PyGui, a window Windows stretches.** On screen, the app's 96-DPI drawing is stretched
  to 125–175%, so the Home icon template captured at 100% did not match. OCR also read the
  stretched pixels. When the region is an element of such a window, `rpa_find_image()`,
  `rpa_wait_image()` and `rpa_ocr()` now read the window's own unscaled drawing (`PrintWindow`)
  and map the boxes back to the screen (fix 45; `options(winrpa.window_capture = FALSE)` reads
  the screen as before).
  - After that, the Home icon was found at every scale.
  - Windows OCR still misread that drawing above 100%. "Export PDF..." came back as
    "Export POF..." at 175%, and never as "Export PDF" at 150%; the adapter accepts D, O or 0
    there. The run summary counts label words exactly, so it lists all 99 of these labels as
    missed at each of the two scales.
  - At `scale = 2` it also left the short LVEF value ("56 %") out of its line. With only that
    setting, 9 rounds gave 90, 36 and 36 ok rows of 99 at 125, 150 and 175%. On 348 captures
    saved from failed checks, `scale = 2` read every field except LVEF, and `scale = 1.25` with
    linear resizing (`options(winrpa.ocr_interp = 1)`) read LVEF in all of them but lost other
    fields. The adapter now asks for the second reading only when a value is missing from the
    first, still requires the exact value, and counts those reads (9, 63 and 63 values at 125,
    150 and 175%, none at 100%).
  - The "No procedure found" popup was sometimes put together in the wrong order, because OCR
    split one row into two lines whose tops differ by a pixel. The adapter now orders words by row.
  - The Ctrl+C read-back of a typed field sometimes left the clipboard empty: 5, 0, 8 and 2 times
    at 100, 125, 150 and 175%, so it is not limited to scaled displays. Its cause is not known. An earlier
    175% run (98 ok, 2 failed) lost its Save step to one, although the screenshot shows the
    path in the field. The adapter now repeats an empty copy up to three times; wrong text still fails.

**Result.** All six builds S-pass at 100% and 175% after the fixes. At 125% and 150% dearpygui
S-passes after them; the other five passed there before the fixes and were not run again. The
Kivy build shares the Dear PyGui adapter and has not been re-run since that adapter changed. 200%
and a second monitor with its own scale were not tested.

### An app that runs as administrator (UIPI)
Windows does not let an ordinary program send input to one that runs as administrator. This test
runs the Win32 and WPF builds with a `requireAdministrator` manifest and drives them twice: from
an ordinary R session, which must stop with a clear error, and from an R session that runs as
administrator, which must complete the normal run. The scripts are in
[uipi/README.md](uipi/README.md).

**Ordinary R, administrator app: X-pass.** 24 of 24 winrpa actions on the two apps stopped with
class `winrpa_uipi`, the slowest in 1.11 s (the limit is 5 s). They cover finding and waiting for
the window, the stress runner's own login, keys, mouse click, drag and wheel, a posted click, and
typing, clicking, closing and Enter in the Save As dialog.

What Windows itself did with the same input, sent past winrpa's check:

| Input | Error reported | What the app received |
|---|---|---|
| `SendInput`, keys | none | nothing |
| `SendInput`, click on "Log in" | none | nothing |
| `PostMessage`, text | Win32 error 5 | nothing |

`SendInput` reports no error, so without the check a script would go on as if it had typed. As a
control, the same script ran against ordinary builds: none of the 32 actions was stopped with
`winrpa_uipi`, and the raw keys, text and click all arrived.

**The app's main window is missing from UI Automation.** In an ordinary session `rpa_windows()`
did not list the main window of either app, while Win32's `EnumWindows` did, with its title and
class. The Save As dialog was visible. In the first run the action checks worked, but the runner's
login waited 30 s for a window it could never see and then ended in a plain timeout. `rpa_window()`
and `rpa_wait_window()` now look the title up through `EnumWindows` as well (fix 48); in the rerun
the login stopped after 1.1 s and 1.0 s.

**Administrator R, administrator app: S-pass.** 9 rounds × 12 procedures each, Save As included:

| | ok | not found | failed | log mismatches | valid PDFs | mean s per procedure |
|---|---|---|---|---|---|---|
| win32-admin | 99 | 9 | 0 | 0 | 99 | 13.4 |
| wpf-admin | 99 | 9 | 0 | 0 | 99 | 9.3 |

The 9 not found are the searches for CP-2026-9999, as they should be. win32-admin ran with the
app's ordinary delays and wpf-admin with `--fast`, so the two times do not compare with each
other. win32-admin ran before fix 48 and was not run again after it. An earlier wpf-admin run was
stopped in round 7 and is not counted: rounds 1–6 had no failure, then winrpa reported that the
desktop was locked or disconnected and stopped acting, and the run was ended.

**Not supported.** A program signed for `uiAccess` may send input to administrator windows. That
needs a code-signing certificate and an install under Program Files, so winrpa does not offer it.
To automate an administrator app, run R as administrator.

## What broke, and what changed in winrpa

### Fixed in winrpa
| # | Found on | Problem | Fix |
|---|---|---|---|
| 1 | Win32 | `rpa_click(method = "auto")` used InvokePattern on ListView rows. For list, grid and tree items, Invoke means "activate", so selecting a search result opened it. | List, data-grid and tree items are clicked with the mouse. |
| 2 | Win32 | `rpa_select()` on a tab whose change handler opens a message box blocked for about 130 s and then failed. Every UIA call into the app stalled with it, because the pattern call is a cross-process SendMessage that doesn't return until the box closes. | Pattern actions run on their own thread and return after `getOption("winrpa.action_timeout", 2)` s with a `winrpa_action_pending` warning. `rpa_select()` gained `method`, and "auto" clicks visible tab items. |
| 3 | Win32, Electron | Message boxes and Save As are *owned* top-level windows. UIA lists them under their owner, not under the desktop, so `rpa_window()`/`rpa_wait_window()` didn't find them. | Window lookup also walks `EnumWindows`, which includes owned windows. |
| 4 | Electron | The same window could be listed twice (UIA root child plus EnumWindows), and an app whose root enumeration failed returned nothing. | HWNDs are de-duplicated, and an EnumWindows-only result is still returned. |
| 5 | Electron recording | Login fields filled before the recording started were recorded as typed steps when they lost focus. | The recorder takes a snapshot of existing field values when it attaches. |
| 6 | Electron recording | Ids made fresh on every render (`btn-aqdm4zr`) were recorded, so the replay failed on the next load. | A button or link whose id ends in a random-looking segment is recorded by its text (`//button[normalize-space(.)="Reports"]`) when that text is unique. |
| 7 | Electron recording | A recording made on a session from `rpa_web_connect()` was emitted as `rpa_web_launch()` plus `rpa_web_goto()`, which opens a separate browser instead of the app. | `rpa_web_connect()` marks Electron sessions; scripts recorded on an attached session start with `rpa_web_connect(port = …)` and leave out the start page. |
| 8 | Recording | `print(flow[, c("action", "value")])` failed because the flow printer needed all columns. | Column subsets print as a plain data.frame. |
| 9 | Every desktop app | Halfway through the chaos 0.4 run, Windows put up a firewall prompt for another program (`adb.exe`, unrelated to the test). It dims the whole screen with a `Shell_SystemDim` layer. `rpa_click(method = "mouse")` clicked into that layer and returned as if it had worked: the Save button never got the click, the Save As dialog stayed open, and every later row failed at "search" after three retries, about 48 s each. | Before a mouse click, `rpa_click()` checks which window is under the click point. If it belongs to another process, winrpa brings the target forward once, then stops with an error of class `winrpa_click_covered` that names the covering window, or says a system prompt is up. The stress runner stops the run on that error instead of failing each row. |
| 10 | WebView2 | Every mouse click on the web page was refused as "covered by another window", and the window named was the app's own main window. UIA reports page elements with the pid of `msedgewebview2.exe`, but the window under the point climbs to the host's top-level window, so item 9's pid check saw a mismatch. | `cpp_window_at_point()` also returns the pid of every window from the hit window up to its root. A click is allowed when the target's pid is in that chain, which covers content another process draws inside the app's window. A third process covering the target is still refused. |
| 11 | WebView2, Electron | Failure dumps (`rpa_step()` and `rpa_wait_for()`) kept 3 levels of the UIA tree. Web content starts 4 levels down, so a dump from a web-hosted app showed only empty panes. | Dumps go 12 levels and 400 nodes deep, settable with `options(winrpa.debug_tree_depth, winrpa.debug_tree_nodes)`. |
| 12 | WinForms | `rpa_scroll_into_view()` needs ScrollItemPattern, which DataGridView cells don't have, so a found row left out of view stayed out of view. | It falls back to LegacyIAccessiblePattern `accSelect` (take focus and select), which makes the cell current and scrolls the grid to it. |
| 13 | Dear PyGui | Windows OCR splits a word where two glyphs nearly touch ("Haemodynami cs", "Medi cati ons"). `rpa_find_text("Haemodynamics")` matched whole words only, so it found nothing and the tab click failed. | When the whole-word search finds nothing, it tries again with the spaces between OCR words dropped. The match must still start and end on word edges, so "dynamics" or "Medicat" don't match. The row returned spans the joined words. |
| 14 | WPF, 20,000 rows | Off-screen rows of a virtualizing grid have no UIA element. `rpa_find()` could not reach them, and `rpa_read_table()` read only the rows on screen. | New `rpa_find_item()`: ItemContainerPattern, `Realize`, then a wait until the row is laid out. `rpa_read_table()` reads page by page through `GridPattern.GetItem`. |
| 15 | WPF, 20,000 rows | An element held from before a scroll could be clicked without checking it still named the same row. | `rpa_click(expect_name =)` scrolls the element in, waits for its rectangle to hold still, reads the name again, and refuses a mismatch with `winrpa_stale_element`. |
| 16 | WPF, grouped grid | The batched read took header text blocks and resize thumbs as cell (0, 0), because UIA answers `GridItem.Row` with 0 for elements without the pattern. Recycled placeholders also overwrote values. Result: 1,707 s, 1 duplicate, 31 CP-2026 rows. | Only elements with the GridItem pattern count as cells; rows, groups and headers never do. Cells with no rectangle are skipped, the first non-empty text is kept, and headers are not walked: 239 s, correct. |
| 17 | WPF, standard virtualization | Reads ran at about 75 ms a row: rows are laid out after `GetItem` returns, so each batch found only a few. | Wait until the realised row's rectangle holds still: about 17 ms a row. |
| 18 | WPF, no virtualization | `rpa_find_all()` over the grid failed with a bare "UIA subtree query failed.", and `rpa_read_table()` retried a timed-out walk of the whole grid twice for every row. | Subtree errors give the HRESULT and say when it is UIA's timeout. `rpa_read_table()` raises that timeout to 2 minutes for its own calls and reads cell by cell after a walk times out. |
| 19 | WPF, no virtualization | With a record open, every UIA search scoped to the window first listed its children, which took 65 s and passed UIA's timeout; a search of the grid listed its 20,000 realised rows. | New `rpa_element_at(x, y, control_type =)`: the element at a screen point, or its nearest ancestor of a type, by hit test and parent walk. It never lists a container. |
| 20 | Qt WebEngine | ValuePattern.SetValue on the bridged Chromium Edit returned success and changed nothing, so `rpa_type()` searched for an empty procedure number. | In auto mode `rpa_type()` reads the value back after SetValue. If it does not match, it focuses the control, selects all and types the text. |
| 21 | Windows CI | `rpa_ocr()` crashed R in every normally optimised build. Its COM interfaces were declared in an anonymous namespace, so GCC assumed nothing else could implement them and turned the calls into traps. Development builds are not optimised and worked. | The interfaces are in a named namespace. |
| 22 | Win32 painted rows | Windows OCR returns nothing, with no error, for an image under 40 px high, and misreads text that touches the edge, so a single grid row often read as empty. | `rpa_ocr()` adds a margin around thin regions. |
| 23 | Headless Edge | With an update waiting, Edge starts a fresh copy of itself and the process winrpa launched exits, so `rpa_web_close()` ended the wrong one and the browser stayed. The connection was also dropped right after the request to close, which cancels it and can lose cookies. | The browser runs in a job object, so the copy is known. Close waits for the browser to quit, then ends what is left. |
| 24 | Windows CI | After `rpa_web_switch_tab()`, a popup that took any time to load read as an empty, finished page. | The switch waits, within its timeout, for the tab's own page. |
| 25 | Win32, 50,000 rows | UIA makes one element per row, so reading or searching a large list took from 8 s to over a minute, and painted rows have no text at all. | New `rpa_listview_info()`, `_read()`, `_find()`, `_select()` and `_rect()` ask the control by message. |
| 26 | Mixed hosting | There was no way to ask which element has the keyboard focus, so a script could not check where Tab had gone. | New `rpa_focused()`. |
| 27 | WinForms on .NET 4.8 | `GridPattern.GetItem`, and any search or walk over a DataGridView's rows, ended the app with a `StackOverflowException`. On .NET 10 the calls work, but reading 1,000 rows over UIA took more than 6 minutes. | `rpa_grid_cell()`, `rpa_grid_info()` and `rpa_read_table()` read WinForms grids through MSAA (`accChild` on the grid's window): rows, cells, headers, hidden rows and columns skipped, display order kept. The cell comes back as a UIA element, so it can be read, scrolled to and clicked. `rpa_read_table()` reports `attr(, "via")`. |
| 28 | WinForms DateTimePicker | `rpa_set_value()` and `rpa_type(mode = "value")` returned success when the control ignored the value. | They read the value back and warn (`winrpa_value_unchanged`), naming neither value when `secret = TRUE`. |
| 29 | Terminals | conhost and Windows Terminal show an app's screen only as text, and winrpa had no way to read it, so a terminal app could be driven blind only. | New `rpa_text_read()` reads the screen through UIA TextPattern: rows, text and screen rectangles, from conhost's single padded range or Windows Terminal's range per row. `rpa_text_find()` finds text by row and column, so a character cell maps to a click point. |
| 30 | Terminals | A console window belongs to `conhost.exe` or `WindowsTerminal.exe`, so its pid does not name the app, and there was no way to find the app's own process. | New `rpa_processes()` lists processes with their parents (Toolhelp32), and `rpa_process_descendants()` walks the tree under a pid, with depth and a guard against pid reuse loops. |
| 31 | Excel | Excel publishes cell formulas, table row counts and the like as custom UIA properties identified by GUID. They are not in the tree, and winrpa could not read them, so a far row of a filtered table, or a cell's formula, could only be checked through COM. | New `rpa_uia_property()` registers the GUID (`IUIAutomationRegistrar`) and reads the property as a string, integer or logical. `rpa_excel_property()` reads one of Excel's 27 by name, and `rpa_excel_properties` lists them. |
| 32 | Uno Skia, 20,000 rows | A row thousands down could not be reached: the list's ItemContainerPattern finds nothing, one mouse-wheel event moves at most a screenful, and there is no scroll bar peer. The list's ScrollPattern works, but winrpa had no call for it. | New `rpa_scroll_percent(target, vertical, horizontal)` reads or sets the position through ScrollPattern, with the same timeout and pending warning as the other pattern actions. |
| 33 | MAUI password Entry | `rpa_type(secret = TRUE)` used ValuePattern.SetValue on any control that has it. A MAUI password Entry is a plain TextBox that masks itself: SetValue showed the secret in clear, read back unchanged, and the app's password stayed empty, so the login failed. | In auto mode a secret goes in by SetValue only when the element is a UIA password control (IsPassword, read by the new `cpp_uia_is_password()`); otherwise the field is selected and the text typed. |
| 34 | Tauri | `rpa_launch(env = )` set nothing on Windows. `base::system2()` there pastes the `NAME=VALUE` strings into the command line after the program name, so the program got them as arguments and its environment was unchanged. | On Windows `rpa_launch()` sets the variables in R's environment while the process is created, then puts the old values back (internal `set_launch_env()`). A live test checks that a child `cmd.exe` sees the variable and that R does not keep it. |
| 35 | JavaFX | The desktop recorder ranks AutomationId first and kept JavaFX's ids, which are "JavaFX" plus a counter for the whole process (WinAccessible), handed out as UIA first asks for each node; `Node.setId()` does not change them. Every showing of a prompt got new ids (in 210 later showings the first showing's id found nothing), so a recorded click on an Alert button could never replay. | `is_stable_automation_id()` rejects `JavaFX` followed by digits only, so the recorder falls back to Name + ControlType. Other ids that merely start with `JavaFX`, such as `JavaFXChart`, still count as stable. |
| 36 | twinBASIC | `rpa_type(secret = TRUE)` on a VB6 password TextBox (`ThunderRT6TextBox`): SetValue put the password in, but UIA's Win32 proxy reads a password Edit of another process as "" instead of failing. `value_took()` took the empty read as "not taken", and the fallback selected with Ctrl+A and typed the password again. Ctrl+A selects nothing in this Edit, so the password went in twice and the login failed. | `value_took()` counts an empty read of a UIA password control (IsPassword) as taken, as it already did a failed read. A control that is not a password field and reads "" still counts as not taken. Headless tests cover both. |
| 37 | Remote Desktop | Under an mstsc window UIA sees the client's own chrome and nothing of the remote app, so `rpa_find()` said "no match" and `rpa_wait_find()` ran to its timeout, with nothing naming the cause. | `rpa_find()` and `rpa_wait_find()` under a remote-desktop client (mstsc, msrdc, Citrix, VM consoles, VNC) stop with class `winrpa_remote_session` (also `winrpa_not_found`), "remote session: pixels only", naming the client; `rpa_wait_find()` gives the client's own chrome 1 s first. New `rpa_remote_client()` names the client of any window. Tests in `test-remote.R` cover the client names, the class and that `rpa_wait_find()` stops within 5 s. |
| 38 | TigerVNC viewer | The remote-client check of fix 37 missed the TigerVNC viewer. Run from its download it is `vncviewer64-1.16.2.exe`; `rpa_launch()` started it by its 8.3 path, so Toolhelp listed the process as `VNCVIE~1.EXE`, and neither name was in the list of client programs, so a selector search there was not stopped as a remote session. | `cpp_process_list()` gives a process whose listed name has a `~` its long file name (`QueryFullProcessImageNameW`, `GetLongPathNameW`). `rpa_remote_client()` also knows VNC and TightVNC viewers by versioned names (`vncviewer64-<version>.exe`). Tests cover the patterns, and a live test starts a copy of `PING.EXE` with a long name and checks the name listed. |
| 39 | TigerVNC viewer | `rpa_wait_find(timeout = 0.2)` under a remote client could end with "Timed out" instead of `winrpa_remote_session`: the timeout ran out between two polls, before the client's 1 s grace was over. | A timeout under a known remote client ends with the classed error too. `test-remote.R` passed 5 runs in a row after the change. |
| 40 | E1 probe, unaware robot | In an unaware process at 125–175%, the screen capture behind OCR, image matching and `rpa_screenshot()` held the top-left part of the screen in physical pixels, while the robot's coordinates are on a scaled-down grid. OCR clicks landed 110–700 physical px off or timed out. | Screen captures go through `blit_screen()`, which copies the physical rectangle and scales it to the caller's size when the two differ. A window capture (`PrintWindow`) is unchanged. Checked on one monitor only. |
| 41 | E1 probe, unaware robot | With fix 40 alone, `rpa_ocr()` of the scaled capture read the labels at `scale = 1` but no words at all at 2 or 3. | Every captured pixel's alpha is set to 255. That the alpha caused it is inferred from the before and after. |
| 42 | E1 | A process's DPI mode was fixed at per-monitor v2, so winrpa could not be tested as another kind of client. | `rpa_try_enable_dpi_awareness(mode =)` and `options(winrpa.dpi_awareness =)`, set before winrpa's first DPI call. |
| 43 | WPF at 175% | A mouse click on an element above the screen's top edge was clamped to the edge and reported success; all 99 rows then timed out waiting for the menu item. | `rpa_click()` clicks the visible part of an element and stops with `winrpa_click_offscreen` when none of it is on the screen; `rpa_mouse_click()`, `rpa_mouse_move()` and `rpa_mouse_drag()` stop the same way for a point off the screen. |
| 44 | Explorer at 175% | A realized list row wider than the visible list had its centre on the list's scroll bar, so the double-click did not open the shortcut. | The click point is hit-tested. If the element there is not the target, part of it or a container, the target is clipped to its containers in turn, then its UIA clickable point is tried; the first point a hit test shows reaches the target is used. |
| 45 | Dear PyGui at 125–175% | In a window Windows stretches (an unaware app), the Home icon template from 100% did not match the stretched screen, and OCR read stretched pixels. | With an element as `region`, `rpa_find_image()`, `rpa_wait_image()` and `rpa_ocr()` read the window's own unscaled drawing (`PrintWindow`) and map the boxes back to the screen; the result's `source` attribute says which was read. `options(winrpa.window_capture = FALSE)` reads the screen. |
| 46 | Administrator app | Input from an ordinary R session to an app that runs as administrator was dropped by Windows without an error, so an action reported success and nothing happened. | winrpa compares the integrity level of its own process and the target's before it acts, and stops with `winrpa_uipi`, naming the program and both levels. New `rpa_integrity_level()`. |
| 47 | Administrator app | `rpa_launch()` of a program that asks for administrator rights gave a warning that `CreateProcess` failed to run it and status 127, without the reason. | It stops with `winrpa_elevation_required`. |
| 48 | Administrator app | UI Automation did not list the main window of an administrator app, so `rpa_wait_window()` ran to its timeout (30 s in the runner's login) with a plain "Timed out". | `rpa_window()`, `rpa_wait_window()` and `rpa_find_all()` stop with `winrpa_uipi` (also `winrpa_not_found`) when the missing window belongs to a higher-integrity process. `rpa_wait_window()` does so after at most 1 s when given a title or pid; by class alone it waits to the timeout first. |

Fixes 1–39 each have a test (headless, or live against `tests/testthat/fixtures/site/login.html`).
Of the E1 fixes, the test suite covers the mode check of 42, the off-screen stop of 43 and the box
mapping of 45. Fixes 40, 41 and 44 were checked only by the E1 runs above.
Fixes 46–48 are covered by `test-integrity.R` and the runs above.

### Handled in the test scripts (limits worth knowing)
- **Delphi/Lazarus controls UIA can't see.** TStringGrid rows have no children in the tree, and
  TSpeedButton (Home, Export PDF) has no window handle. The scripts click these at the
  design-time offset, scaled by the measured size of a control UIA *can* see. This is the
  normal approach for VCL apps; `rpa_click_image()` is the other option.
- **Unnamed edits in reverse order.** The Pascal login TEdits have no names, and UIA lists them
  bottom-up (password first). The scripts sort by screen position.
- **Three kinds of warning.** Pascal uses TaskDialogs, Win32 uses MessageBox, and Electron
  mixes in-page modals with native boxes. The native ones are all owned `#32770` windows of the
  app's pid, so one helper answers them. The in-page ones need the DOM.
- **Electron mixes both worlds.** Two warnings are in-page and two are native (the session
  warning and Save As). A pure-CDP script can't answer the native ones, so the adapter uses
  `rpa_window(pid = ...)` for those.
- **`rpa_launch()` returns no pid.** The scripts get the pid from the first window they find
  (`rpa_element_info(w)$pid`) and scope every later lookup to it.
- **No assertion means "ok".** `rpa_step()` reports success if no call errors, as in the
  as-generated replay above. The stress runner checks the app's event log and the PDF header
  after each row. Generated loops should add a check before you trust their run log.
- **OCR reads everything in the window's rectangle,** including a message box or popup that is
  over it. A check by OCR must not match words a warning could also contain (Tk's "No procedure
  found" against "procedure found"), and a wait for a word answers open warnings first.
- **Check where a typed path ended up, not only that the file appeared.** A Textual field shows
  only the end of a long path, and `\Users\...` with a lost `C:` still saves to the right file.
  The terminal runner reads back both ends of the field and compares the path the app logged
  with the one typed.
- **A canvas page has a DOM but no content.** CDP proves the page loaded, then OCR does the rest. Read small, grey or white-on-blue text from its own crop at scale 3, and compare values on a folded form (O/0, I/l/1, no spaces).
- **A virtualised grid shows only what is on screen.** Excel has a cell in the UIA tree only while it is in view, and activating a sheet keeps its scroll. Bring a cell into view (the Name Box, `Goto`) before reading it, and read typed cell text after Enter: the Formula Bar has no ValuePattern.
- **WinUI popups outlive their content.** After a minimise and restore, a WinUI 3 app can leave empty popup windows over its controls, and they take mouse clicks. Count a popup as open only when it holds the item you want, and press an element a popup covers through UIA.
- **An embedded Chromium may give a robot nothing but pixels.** CefSharp's WPF control renders offscreen: UIA sees one Image, and `--force-renderer-accessibility` does not change that. Look for a DevTools port in the app's own process first, then for the page in UIA, and read a text field back only after it has lost focus, since the caret changes what OCR reads.
- **A UWP app is three processes.** Match the ApplicationFrameWindow by title, take the pid from the CoreWindow inside it, look for the MessageDialog as a `Shell_Dialog` of the app's pid and for Save As in PickerHost.exe, and do not expect UIA answers from a minimised, suspended app.
- **Through Remote Desktop there are only pixels and scan codes.** Expect `winrpa_remote_session` from any selector, read with OCR, send keys with `use_scancode = TRUE`, and do not count on the session clipboard for read-back: xrdp's stopped answering after the first login. Fold `1`/`l`/`I`/`|` and `O`/`0` when comparing OCR with typed text.
- **An MFC property grid is one element.** `CMFCPropertyGridCtrl` gives UIA no rows and no pattern to read; read it by OCR of its own rectangle, and drive the ribbon through UIA, which MFC's ribbon does expose (with enabled state) although its buttons have no windows.
- **Access forms take keys, not UIA values.** Text boxes refuse SetValue and commit only when the focus leaves, a control's name gains `Detail Section, ` while it has the focus, and the tab control has no TabItems: click and type, match the name with or without the prefix, and click page captions found by OCR.
- **SDL2 apps want scan codes.** Kivy (SDL2) ignores Ctrl+A/Ctrl+C sent as virtual keys; send them with `rpa_key_chord(use_scancode = TRUE)`. Windows OCR can also drop white-on-grey button text when brighter text is in the same read: read a thin strip holding only the buttons.
- **A VNC web client is a sign-in form plus a canvas.** noVNC and Guacamole give CDP a DOM with the sign-in inputs but none of the app: sign in over CDP, then work by OCR of the page area, and expect no `winrpa_remote_session` there (only the TigerVNC viewer is known as a remote client). Check that a sign-in form was really sent (Guacamole's first Login click often sent nothing), keep Chrome's page visible when covered (`--disable-backgrounding-occluded-windows`), and match a prompt on its own text: OCR also reads the dialog behind it.
- **GTK on Windows is pixels only, and a dead app looks like a missing element.** Neither MSYS2 GTK build exposes UIA content. Read GTK 4's window inside its shadow (14, 12, 14, 17 px), and check the app's process when its window cannot be read, so a crash stops the run instead of failing each later row. A GTK 4 app that shows many top-level windows can run out of GDI objects; `window.csd { transition: none; }` stopped that here.
- **A window bigger than the screen at a high scale.** A WPF window sized in DIPs can be taller than the screen at 175%. Maximize a main window that does not fit before driving it (`cis_fit_to_screen()`); winrpa refuses clicks it cannot reach (`winrpa_click_offscreen`).
- **An Explorer file list is virtualized.** Only the items scrolled into view are in the UIA tree; find a shortcut with `rpa_find_item()` on the "Items View" list.
- **Windows OCR on an unaware app's drawing is less sure at 125–175%.** It read "Export PDF..." as "Export POF...", "expire" once as "expre", and dropped short values such as "56 %" from their line. Match such words loosely where a misread cannot be confused with anything else. For a value, ask for a second reading at another `scale` and `options(winrpa.ocr_interp =)`, and still compare it exactly.
- **OCR line numbers are not reading order.** One row can come back as two "lines" a pixel apart. Order words by vertical centre, then by `x`, before matching a sentence.
- **An empty clipboard after Ctrl+C is not proof of an empty field.** Dear PyGui's copy left it empty now and then at every scale but 125%. Clear the clipboard, copy again, and compare the text exactly.
- **A run that aborts before the app is up leaves evidence too:** a full-screen capture and the list of top-level windows with their pids (`cis_abort_evidence()`).

### Environment traps (not winrpa bugs)
- **AVG auto-sandbox.** AVG ran the freshly built, unsigned exes in its sandbox on first launch.
  Window classes become `snx:<exe>_{GUID}:<class>` and the files the app saves go to a virtual
  drive, so the run "succeeds" with no PDFs. The first Win32 run and the first Pascal run failed
  this way. The scripts now stop at login with a clear message if a window class starts with
  `snx:`. Fix it with an AVG exception for `stress\`; the tests don't change security settings.
- **A stale Explorer window.** A leftover `launch` Explorer window was found first, while the new
  one covered it, so the double-click landed on the wrong window. The scripts close old `launch`
  windows and focus the new one before the double-click.
- **A unit-name clash only Delphi rejects.** The shared source declared a global `MainForm`
  in unit `mainform`. FPC accepts that; Delphi stops with E2004 "Identifier redeclared". The
  global is now `CisMain`. After a failed build the IDE also kept compiling its open, stale copy
  of the unit until the editor tab was closed.
- **WSLg takes over GTK in an xrdp session.** WSLg sets `WAYLAND_DISPLAY` in every WSL process, so
  xfwm4, xfdesktop and xfce4-panel started by xrdp opened on WSLg: the panel appeared as a window
  on the Windows desktop and the session had no window manager. `~/.xsession` and `rdp/app.sh`
  unset it and set `GDK_BACKEND=x11`.
- **WSL ends a `wsl.exe` call's process session when the call returns.** An app started with
  `nohup ... &` died with it. `rdp/app.sh` waits until `setsid` has made the app its own session
  leader before it returns.
- **Delphi CE has no command-line compiler.** dcc32 prints "This version of the product does not
  support command line compiling." The Delphi build happens in the IDE; see
  [pascal/README.md](pascal/README.md).

## Reproduce
```
Rscript stress/run_stress.R all 1 --fast --chaos 0.3 --seed 9
Rscript stress/run_stress.R delphi 1 --fast --chaos 0.3
Rscript stress/record_electron.R
Rscript stress/replay_electron.R edited
Rscript stress/run_stress.R wpf 2 --fast --chaos 0.4 --seed 31
Rscript stress/run_stress.R webview2-uia 2 --fast --chaos 0.4 --seed 31
Rscript stress/run_stress.R qt 2 --fast --chaos 0.4 --seed 31
Rscript stress/run_stress.R qt-qtdialog 2 --fast --chaos 0.4 --seed 31
Rscript stress/run_stress.R dearpygui 9 --fast --chaos 0.3 --seed 21 --answer-no-once
Rscript stress/run_stress.R swing 9 --fast --chaos 0.3 --seed 21 --answer-no-once
Rscript stress/run_stress.R swing-jab 9 --fast --chaos 0.3 --seed 21 --answer-no-once
Rscript stress/run_stress.R swing-jab-off 1 --limit 2 --fast
Rscript stress/run_stress.R wpf-20k 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R wpf-20k-typenames 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R wpf-20k-group 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R wpf-20k-novirt 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R mshtml 9 --direct --fast --chaos 0.2 --seed 11 --answer-no-once
Rscript stress/run_stress.R hta 9 --direct --fast --chaos 0.2 --seed 11 --answer-no-once
Rscript stress/run_stress.R pyside 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R pyside-nonames 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R pyside-qtdialog 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R pyside-qml 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R pyside-qml-window 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R pyside-qml-plain 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R pyside-qml-bare-a11y 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R pyside-qml-bare 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R pyside-web 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R pyside-web-uia 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R win32-50k 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R win32-50k-x86 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R win32-50k-drawn 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R atl 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R axhost 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R wpfhost 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R wpfhost-net48 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R formshost 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R formshost-net48 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R flutter 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R tn3270-s3270 9 --direct --chaos 0.2 --seed 30
Rscript stress/run_stress.R tn3270-wc3270 9 --direct --chaos 0.2 --seed 30
Rscript stress/run_stress.R flutter-noids 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R wx 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R wx-grid 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R tk86 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R tk90 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R ctk 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R tui-conhost 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R tui-wt 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R console-conhost 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R console-wt 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R excel-ui 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R excel-com 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R canvas 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R winui 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R winui-unpackaged 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R cefforms-cdp 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R cefforms-cdp-a11y 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R cefforms 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R cefforms-a11y 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R cefwpf-cdp 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R cefwpf-cdp-a11y 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R cefwpf 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R cefwpf-a11y 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R uwp 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R avalonia 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R avalonia-noids 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R avalonia-20k 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R avalonia-ecg 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R uno-skia 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R uno-skia-noids 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R uno-skia-20k 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R uno-skia-ecg 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R uno-winappsdk 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R uno-winappsdk-20k 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R maui 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R maui-noids 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R maui-20k 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R maui-blazor 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R maui-blazor-uia 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R tauri 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R tauri-port0 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R tauri-busy 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R tauri-uia 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R wails 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R wails-uia 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R neutralino 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R neutralino-uia 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R javafx 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R mfc 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R twinbasic 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R access 9 --direct --fast --chaos 0.2 --seed 11 --answer-no-once
Rscript stress/run_stress.R kivy 9 --direct --fast --chaos 0.3 --seed 21 --answer-no-once
Rscript stress/run_stress.R rdp-tk 9 --chaos 0.2 --seed 27
Rscript stress/run_stress.R rdp-electron 9 --chaos 0.2 --seed 27
Rscript stress/run_stress.R vnc-tk 9 --chaos 0.2 --seed 28
Rscript stress/run_stress.R novnc-tk 9 --chaos 0.2 --seed 28
Rscript stress/run_stress.R guac-tk 9 --chaos 0.2 --seed 28
Rscript stress/run_stress.R vnc-electron 9 --chaos 0.2 --seed 28
Rscript stress/run_stress.R novnc-electron 9 --chaos 0.2 --seed 28
Rscript stress/run_stress.R guac-electron 9 --chaos 0.2 --seed 28
Rscript stress/run_stress.R gtk3 9 --direct --fast --chaos 0.3 --seed 21 --answer-no-once
Rscript stress/run_stress.R gtk4 9 --direct --fast --chaos 0.3 --seed 21 --answer-no-once
cmd /c stress\dpi\build_msvc.cmd
bash stress/dpi/run_matrix.sh <out-dir> <templates-dir> 100 125 150 175
bash stress/dpi/run_rounds.sh <out-dir> 100 125 150 175
powershell -File stress\uipi\run_uipi.ps1 -Control
powershell -File stress\uipi\run_uipi.ps1
```
Outputs go to `stress/out/` (ignored by git): per-app results, step logs, the PDFs and `summary.csv`.
