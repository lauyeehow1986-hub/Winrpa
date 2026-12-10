# CardioSys — Pascal (Lazarus and Delphi)

One code base, two compilers. The forms are built in code (no `.lfm`/`.dfm`), so the same
units compile under Lazarus/FPC and Delphi. Synthetic data only; login `cardio1` / `Test-1234`.

What makes it a hard RPA target, on purpose:

- Results are in a `TStringGrid`: one childless pane in UI Automation, no rows or cells.
- **Home** and **Export PDF** are `TSpeedButton`s: no window handle, so they are absent from the tree.
- Edit boxes have no accessible names, and UIA lists the two login boxes bottom-up.
- Warnings are `MessageDlg` (TaskDialog-style `#32770` windows titled "Warning",
  "Confirmation" or "CardioSys"), so find them by process id, not by title.

## Build with Lazarus 4.x

```powershell
C:\lazarus\lazbuild.exe stress\pascal\cardiosys.lpi
```

This builds `stress\pascal\cardiosys-pascal.exe`.

## Build with Delphi 13 Community Edition

**IDE:**

1. Open `stress\pascal\CardioSysDelphi.dpr` with *File → Open Project*. Delphi creates `CardioSysDelphi.dproj` next to it.
2. In the Projects window, choose **Win32** as the target platform. Debug or Release both work.
3. Run *Project → Build CardioSysDelphi*. Depending on the project options, the exe is
   `stress\pascal\CardioSysDelphi.exe` (the default when Delphi makes the `.dproj` from the `.dpr`)
   or `stress\pascal\Win32\<config>\CardioSysDelphi.exe`. The runner looks in both places.

**Command line:** this needs Professional or above. Community Edition's `dcc32.exe` stops with
"This version of the product does not support command line compiling."

```powershell
& "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc32.exe" -B -NSSystem;Vcl;Winapi -E.\Win32\Release -NU.\Win32\Release\dcu CardioSysDelphi.dpr
```

Run this from inside `stress\pascal`.

The Delphi build titles its main window `CardioSys — Pascal` and says "Built with Delphi" in the
status bar. It writes its event log to `%TEMP%\cardiosys\pascal-events.jsonl` with `"build":"delphi"`.

## Run

```powershell
.\cardiosys-pascal.exe --fast --chaos 0.3 --seed 1
```

| Option | Meaning |
|---|---|
| `--chaos <0..1>` | chance of a "Session will expire" warning on each tab change and export (default 0.2) |
| `--seed <n>` | random seed |
| `--data <csv>` | procedures file (default: `stress\data\procedures.csv`, found by walking up) |
| `--fast` | 0.3 s splash instead of 2–6 s |

Stress-test either build with the runner:

```powershell
Rscript stress\run_stress.R pascal 1
Rscript stress\run_stress.R delphi 1
```
