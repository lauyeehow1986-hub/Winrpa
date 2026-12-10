# CardioSys stress apps — implementation plan

**Goal:** Build the three CardioSys apps in `stress/DESIGN.md` and a winrpa stress runner that
drives each through the full workflow over a run list.

**Architecture:** One shared data folder and one shared behaviour contract (below). Each app is
self-contained in its own folder and reads `stress/data/procedures.csv`. The R runner uses only
winrpa's public API.

**Tech stack:** Electron (npm dev dependency), C++17 Win32 (Rtools g++, comctl32/comdlg32/ole32),
Object Pascal (Lazarus 4.8 / FPC 3.2.2 `lazbuild`; same units open in Delphi 13 CE), R + winrpa.

**Spec:** `stress/DESIGN.md`

## Global constraints
- Synthetic data only. Test login `cardio1` / `Test-1234`.
- Window titles: login `CardioSys — Sign in`, main `CardioSys — <Electron|Win32|Pascal>`.
- Command line (all apps): `--chaos <0..1>` (default 0.2), `--seed <int>` (default: time),
  `--data <procedures.csv>` (default `stress/data/procedures.csv` found by walking up from the
  executable), `--fast` (splash 0.3 s, for tests).
- Warning text, exactly:
  - `Record not filled: <field> is missing. Continue anyway?` (Yes/No)
  - `Unsigned report. Export a draft copy?` (Yes/No)
  - `Session will expire in 5 minutes.` (OK)
  - `No procedure found for <number>.` (OK)
  - `Invalid user ID or password.` (OK)
- Warning triggers: `missing_field` non-empty → "Record not filled" when leaving *Medications*
  for *Reports*; `signed = N` → "Unsigned report" on *Export PDF*; chaos roll on every tab change
  and on Export → "Session will expire".
- Suggested file name `<proc_no>_cath_report.pdf`; PDF contains `CardioSys`, the procedure number
  and the patient name.
- Event log: one JSON object per line in `%TEMP%\cardiosys\<app>-events.jsonl` with keys
  `ts` (ISO 8601), `app`, `event` (`start|login_ok|login_fail|search|open|tab|dialog|saved|home`)
  and event-specific keys (`proc_no`, `tab`, `text`, `answer`, `path`, `bytes`).
- `stress/` is in `.Rbuildignore`; `node_modules/`, `*.exe`, `lib/`, `backup/`, `out/` are git-ignored.

## Review focus
1. A dialog that appears while winrpa is typing (chaos on tab change) — the runner must answer
   it, then repeat the step it interrupted.
2. Save As when the file already exists — the Windows "replace?" prompt must be answered Yes.
3. The unknown procedure number — the runner records it as "not found", does not count it as a
   failure, and carries on with the next row.
4. Slow start (6 s splash) — login must wait for the main window, not a fixed sleep.
5. Answering No to "Record not filled" — the app stays on *Medications*; the runner's default is
   Yes, but a `--answer-no-once` runner flag checks it recovers.

---

### Task 1: Shared data, launchers, ignore rules
**Files:** create `stress/data/procedures.csv`, `stress/data/run_list.csv`,
`stress/data/README.md`, `stress/launch/make_shortcuts.ps1`, `stress/.gitignore`; modify `.Rbuildignore`.
- [ ] `procedures.csv` columns: `proc_no,mrn,patient_name,dob,sex,procedure,proc_date,cardiologist,lvef,ao_pressure,lv_edp,cardiac_output,medications,missing_field,signed`; 30 rows `CP-2026-0001`…`0030`; ~1/3 with a `missing_field`, ~1/4 `signed = N`; medications `;`-separated.
- [ ] `run_list.csv` column `proc_no`: 12 rows including `CP-2026-9999`.
- [ ] `make_shortcuts.ps1` writes `CardioSys Electron.lnk`, `CardioSys Win32.lnk`, `CardioSys Pascal.lnk` into `stress/launch/`.
- [ ] Verify: `Rscript -e "nrow(read.csv('stress/data/procedures.csv'))"` prints 30.

### Task 2: Electron app (`stress/electron/`)
**Files:** `package.json`, `main.js`, `preload.js`, `renderer/index.html`, `renderer/app.js`, `renderer/style.css`.
- Login, splash and main views are one window (title changes). Search results in a `<table>`; tabs as buttons; ids on the Export and Home buttons are generated per load (`btn-<random>`).
- "Record not filled" and "Unsigned report" are **in-page** modals; "Session will expire" and Save As use Electron's native `dialog` (`showMessageBox`, `showSaveDialog`).
- Main process starts with `--remote-debugging-port` only when `CARDIOSYS_CDP_PORT` is set (winrpa's `rpa_electron_launch()` passes its own flag).
- [ ] Verify: `npm start -- --fast` opens; a winrpa session attaches with `rpa_electron_launch()`; manual pass through the workflow writes a PDF and the event log.

### Task 3: Win32 app (`stress/win32/main.cpp`, `build.sh`)
- Dialog-style windows built with `CreateWindowEx` and control IDs; results in a report-mode ListView; tabs via `WC_TABCONTROL`; Home and Export on a toolbar (`TOOLBARCLASSNAME`) whose buttons have text.
- Warnings via `MessageBoxW` (owner = main window). Save As via `IFileSaveDialog`.
- [ ] Verify: `bash stress/win32/build.sh` produces `stress/win32/cardiosys-win32.exe`; `rpa_window_find()` finds `CardioSys — Win32`; `rpa_element_tree()` shows the ListView items.

### Task 4: Pascal app (`stress/pascal/`)
**Files:** `cardiosys.lpi`, `cardiosys.lpr`, `mainform.pas`, `cisdata.pas`, `build.ps1`.
- Forms built in code (no `.lfm`). `TStringGrid` results, `TPageControl` tabs, `TSpeedButton` Home and Export on a `TPanel` toolbar, `MessageDlg` warnings, `TSaveDialog`.
- Only Delphi/FPC-common units (`SysUtils, Classes, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Grids, Buttons, Dialogs`), `{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}`.
- [ ] Verify: `lazbuild stress/pascal/cardiosys.lpi` builds `cardiosys-pascal.exe`; the grid rows and the speed buttons do **not** appear in `rpa_element_tree()` (that is the point).

### Task 5: winrpa runner (`stress/run_stress.R`, `stress/R/*.R`)
- `cis_launch(app)` — opens Explorer at `stress/launch/`, double-clicks the shortcut.
- `cis_answer_dialogs(app_pid)` — while a modal owned by the app is showing: read its text, click Yes/OK (or No once with `--answer-no-once`), log it.
- `cis_do_one(app, proc_no, out_dir)` — search, open, tabs, Export, Save As (type full path, Save, answer replace prompt), Home. Each step wrapped in `rpa_step()` with dialog handling and a retry.
- App-specific locators live in `stress/R/<app>.R` (`electron.R` uses `rpa_web_*`; `win32.R` UIA selectors; `pascal.R` UIA for windowed controls, image-template click for speed buttons and keyboard for the grid).
- [ ] `Rscript stress/run_stress.R win32 1` saves 11 PDFs (12 rows − 1 unknown) into `stress/out/win32/` and prints a summary; same for `electron` and `pascal`.
- [ ] Runner cross-checks `out/` against the app's event log.

### Task 6: Recorded run
- [ ] Record one procedure per app with winrpa's recorder, emit with `data = "stress/data/run_list.csv"` parameterising the procedure number, run the generated script; save the generated scripts under `stress/recorded/` and note what had to be edited by hand.

### Task 7: Stress run and report
- [ ] `Rscript stress/run_stress.R all 3 --chaos 0.4` and write `stress/REPORT.md`: success rate, time per procedure, every failure with its screenshot path, and the winrpa gaps found.
- [ ] Commit and push.
