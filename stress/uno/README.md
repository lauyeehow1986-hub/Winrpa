# CardioSys, Uno Platform

CardioSys in Uno Platform (Uno.Sdk 7), started from `dotnet new unoapp -preset blank -o uno
-n CardioSys.Uno -tfm net10.0 -platforms desktop windows -theme fluent -markup xaml -tests none`.
One source, two heads:

| Head | Target | Window | What UIA sees |
|---|---|---|---|
| Skia desktop (`uno-skia*`) | `net10.0-desktop` | one HWND, class `UnoPlatformRegularWindow` | only the automation peers Uno publishes for its Skia-drawn controls |
| WinAppSDK (`uno-winappsdk*`) | `net10.0-windows10.0.26100` | `WinUIDesktopWin32WindowClass` | real WinUI 3 peers |

The sign-in window is renamed in place to "CardioSys — Uno" after login. The in-app warnings
("No procedure found", "Record not filled", "Unsigned report", "Session will expire") are
ContentDialogs drawn inside the window. Export PDF... is on the Actions menu bar; Save As is
GetSaveFileNameW. Both heads log to `%TEMP%\cardiosys\uno-events.jsonl`.

Switches: `--no-ids`, `--rows 20000` (a 20,000-row virtualised ListView), `--ecg` (a drawn ECG
strip with no peer that must be clicked before export), and the usual `--chaos P --seed N --fast
--data FILE`.

The 20k list behaves differently on the two heads. On WinAppSDK, `rpa_find_item()`
(ItemContainerPattern) finds an unrealised row and scrolls it into view. On Skia the same call
returns nothing, and one mouse-wheel event moves the list at most about a screenful (9 rows),
whatever its delta, so 7,000 rows down would be about 800 wheel events. The Skia list's
ScrollPattern does work, so the adapter jumps near the row with `rpa_scroll_percent()` and
then finds it among the realised rows.

## Build

Needs the .NET 10 SDK. Uno.Sdk and its packages come from NuGet.

```powershell
$env:DOTNET_CLI_TELEMETRY_OPTOUT = "1"
cd stress\uno\CardioSys.Uno

# Skia desktop head -> bin\Release\net10.0-desktop\CardioSys.Uno.exe
dotnet build -c Release -f net10.0-desktop

# WinAppSDK head, unpackaged and self-contained -> ..\build\winappsdk\CardioSys.Uno.exe (ignored by git)
dotnet publish -c Release -f net10.0-windows10.0.26100 -r win-x64 -p:WindowsPackageType=None -p:WindowsAppSDKSelfContained=true -p:SelfContained=true -o ..\build\winappsdk
```

## Run

```powershell
Rscript stress/run_stress.R uno-skia 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R uno-winappsdk 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R uno-skia-noids 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R uno-skia-20k 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R uno-winappsdk-20k 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R uno-skia-ecg 9 --direct --fast --chaos 0.2 --seed 11
```
