# CardioSys, twinBASIC (VB6-style)

CardioSys as a VB6-style app built with twinBASIC, as a 32-bit exe. It has the same workflow,
data and event log as the other builds (`%TEMP%\cardiosys\twinbasic-events.jsonl`). It is a
synthetic test target for winrpa, not medical software.

The point of this build is VB6's **windowless controls**. Every Label and Shape is painted by
the form and has no window, so UI Automation (which sees a VB6 form only through its
MSAA/Win32 proxy) cannot see them. In this app that is all the text a user reads: the captions,
the results grid, the record page's tabs, the field names and values, and the status bar.

## Source

The project is generated from text, so it can be reviewed and diffed:

- [src/CardioSys.twin](src/CardioSys.twin): `Sub Main`, options, data, the event log,
  `MessageBoxW` prompts, `GetSaveFileNameW` Save As and the PDF writer (byte for byte the
  same PDF as the other builds).
- [src/frmSignIn.twin](src/frmSignIn.twin), [src/frmSplash.twin](src/frmSplash.twin),
  [src/frmMain.twin](src/frmMain.twin): the forms' code.
- [make_project.py](make_project.py) writes `build\CardioSysTB.twinproj` (a zip) from these
  files. It also writes the form layouts (the designer JSON), using
  [control_defaults.json](control_defaults.json).

Three twinBASIC details the generator handles:

- **Source must have CRLF line ends.** With LF only, the IDE counts every line twice and
  ` _` line continuations break. You then get TB5182/TB5184 errors, and linker errors at line
  numbers past the end of the file.
- **Menus are built from the last child to the first**, at every level, so the generator
  stores them reversed.
- **A menu item needs `WindowList = False`.** The Menu entry in `control_defaults.json` was
  copied from a sample project's MDI window-list menu, which has it True. With True, every
  item was built as a submenu (it showed a `>` arrow): a click left the menu open and no
  `_Click` event fired. The generator sets it False for every menu.

## Build

Needs the twinBASIC IDE. The tests used **twinBASIC BETA 1063** (release `beta-x-1063`,
16 Dec 2026). It came from the twinbasic/twinbasic GitHub releases as
`twinBASIC_IDE_BETA_1063.zip`, 44,414,431 bytes, and needs no install. Unzip it to
`%USERPROFILE%\winrpa-tools\twinBASIC-1063`, or set `TWINBASIC` to its folder. Its first start
asks you to accept the licence. Command-line builds work with the free Community edition.

```powershell
stress\twinbasic\build.cmd
```

This runs `twinBASIC.exe <project> --buildAndExit32`, which takes about 3 s. The output is
`build\Build\CardioSysTB_win32.exe` (x86, about 1.1 MB).

If the code does not compile, the IDE stays open with the errors in its DIAGNOSTICS panel, and
the build does not exit.

Options: `--chaos`, `--seed`, `--fast` and `--data`.

## What the app shows the robot

- **Window classes:** `ThunderRT6FormDC` forms, `ThunderRT6TextBox`, `ThunderRT6CommandButton`
  and `ThunderRT6ListBox`.
  - Titles are "CardioSys — Sign in", "CardioSys — Loading" (the splash, borderless) and
    "CardioSys — twinBASIC".
- **What UIA sees.**
  - Sign-in: the two Edits (nameless) and the "Log in" Button.
  - Main window: the Buttons (Home, Refresh, Print, Search, Open), the one Edit, the documents
    ListBox and the menu bar (File, Actions, with named items).
  - UIA lists a form's controls in reverse order, so the Edits are sorted by position.
- **What UIA does not see:** every Label, including the grid's headings and cells, the tabs and
  the status bar.
- **Prompts:**
  - Message boxes are `MessageBoxW` (`#32770`).
  - Save As is `GetSaveFileNameW` with `OFN_EXPLORER` (the shell's common dialog), titled
    "Save report as".

The adapter ([../R/twinbasic.R](../R/twinbasic.R)) drives the windowed controls through UIA.
It reads the Labels by OCR and clicks them with the mouse. Each step is checked by what OCR
reads back on the window (F-pass).
