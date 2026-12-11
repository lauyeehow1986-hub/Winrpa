# CardioSys — Qt 6 Widgets (C++)

The same synthetic CardioSys as the other builds, written in C++17 against Qt 6 Widgets
(`main.cpp`, one file). Qt draws its own controls and exposes them to UI Automation through the
accessibility bridge in `platforms/qwindows.dll`, so this build tests winrpa against a toolkit
that has no native Win32 controls at all.

## Build
Needs Qt 6 for MSVC 2022 64-bit (tested with 6.12.1 from the Qt online installer, with its
bundled CMake and Ninja) and Visual Studio's C++ tools.

```
stress\qt\build.cmd
```

`build.cmd` sets up the VS x64 environment, configures with CMake + Ninja into `qt\build\`, and
runs `windeployqt` so `qt\build\CardioSysQt.exe` runs without Qt on PATH. Set `QT_DIR` first if
Qt isn't at `C:\Qt\6.12.1\msvc2022_64`. The build folder is ignored by git.

## Run
```
qt\build\CardioSysQt.exe [--chaos 0.3] [--seed 31] [--fast] [--qt-dialog] [--data <run_list.csv>]
```
- Log in as `cardio1` / `Test-1234` (synthetic test account).
- `--qt-dialog` makes Save As Qt's own `QFileDialog` instead of the shell dialog. Its
  "replace?" prompt is then a `QMessageBox` captioned "Save report as".
- Events go to `%TEMP%\cardiosys\qt-events.jsonl`.

Stress runs: `Rscript stress/run_stress.R qt 2 --fast --chaos 0.4 --seed 31`, and `qt-qtdialog`
for the Qt-dialog variant. The adapter is [../R/qt.R](../R/qt.R).
