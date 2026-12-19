# CardioSys, JavaFX

CardioSys as a JavaFX app: one source file, [CardioSysFX.java](CardioSysFX.java), using only
`javafx.controls`. It has the same workflow, data and event log as the other builds
(`%TEMP%\cardiosys\javafx-events.jsonl`). It is a synthetic test target for winrpa, not
medical software.

## Build

Needs JDK 25 (Eclipse Adoptium, at the path in [build.cmd](build.cmd)) and the OpenJFX SDK.
The tests used **OpenJFX 25.0.5** for Windows x64, from Gluon:
`https://download2.gluonhq.com/openjfx/25.0.5/openjfx-25.0.5_windows-x64_bin-sdk.zip`
(54,755,373 bytes, SHA-256 `fb7b9897164dc61100bebe21e6b639fc8becec18d7eed588fd17912d986e714c`).
OpenJFX is GPL v2 with the Classpath exception. Unzip it under `%USERPROFILE%\winrpa-tools`
(giving `javafx-sdk-25.0.5`), or anywhere and set `JAVAFX_SDK`.

```powershell
stress\javafx\build.cmd
```

This compiles to `build\classes`. There is no exe: the SDK has the module jars (`lib`) and
native DLLs (`bin`) the java launcher needs, but jpackage would also need the separate jmods.
The adapter ([../R/javafx.R](../R/javafx.R)) starts it as

```powershell
& "C:\Program Files\Eclipse Adoptium\jdk-25.0.4.7-hotspot\bin\javaw.exe" --module-path "$env:USERPROFILE\winrpa-tools\javafx-sdk-25.0.5\lib" --add-modules javafx.controls -cp stress\javafx\build\classes CardioSysFX --chaos 0.2 --seed 11 --fast
```

Options: `--chaos`, `--seed`, `--fast`, `--rows` (default 2000) and `--data`.

## What the app shows the robot

- **Process `javaw.exe`; every window is a Glass window** (`GlassWndClass-GlassWindowClass-N`,
  with N counting up). Titles are "CardioSys — Sign in", then "CardioSys — JavaFX". Alerts are
  titled "CardioSys". The splash screen is undecorated and has no title.
- **Real UIA.** JavaFX's own provider (WinAccessible) exposes the controls: `Edit` fields named
  by their `setLabelFor` label, `Button`, `TabItem`, a `Table` (not `DataGrid`), and `Text` for
  labels.
  Each Label shows up twice, as a `Text` with a child `Text` of the same name.
- **AutomationId is `"JavaFX"` plus a counter for the whole process,** given out when UIA
  first asks for a node, so ids follow query order, not tree order. On the sign-in window the
  Window is JavaFX1, the User name field JavaFX2 and its label JavaFX4. `Node.setId()` has no
  effect on it.
- **Prompts are Alerts.** The session warning is one `Alert` object shown again each time;
  every other prompt is a new `Alert`. "Record not filled" holds the tab change on
  Medications until it is answered.
- **Save As is `FileChooser`,** i.e. the shell's common dialog (`#32770`, "Save report as"),
  with the shell's own "already exists" prompt.
- **Home** is a graphic-only toolbar button (a drawn house) with the tooltip "Home". UIA gives
  it no Name and no HelpText: the tooltip is not exposed, so the adapter takes the leftmost
  unnamed Button.
