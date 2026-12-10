# CardioSys stress test: results

winrpa was run against three builds of the same synthetic cardiology information system
(see [DESIGN.md](DESIGN.md)): **Electron** (driven over CDP, with native dialogs over UI Automation),
**plain Win32 C++**, and **Object Pascal** built twice, with Lazarus (LCL) and with Delphi 13
Community Edition (VCL).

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
<!-- RESULTS -->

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

Each fix has a test (headless, or live against `tests/testthat/fixtures/site/login.html`).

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
- **Delphi CE has no command-line compiler.** dcc32 prints "This version of the product does not
  support command line compiling." The Delphi build happens in the IDE; see
  [pascal/README.md](pascal/README.md).

## Reproduce
```
Rscript stress/run_stress.R all 1 --fast --chaos 0.3 --seed 9
Rscript stress/run_stress.R delphi 1 --fast --chaos 0.3
Rscript stress/record_electron.R
Rscript stress/replay_electron.R edited
```
Outputs go to `stress/out/` (ignored by git): per-app results, step logs, the PDFs and `summary.csv`.
