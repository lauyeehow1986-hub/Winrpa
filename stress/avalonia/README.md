# CardioSys, Avalonia UI

CardioSys in Avalonia 12 (Fluent 2 theme), started from `dotnet new avalonia.mvvm -o avalonia
-n CardioSys.Avalonia -f net10.0` and rewritten as code-behind. The worklist is the Avalonia
DataGrid; the record view is a TabControl. Message boxes are Avalonia windows (class `Window`,
named "CardioSys"), not #32770. "Record not filled" is an overlay drawn inside the main window.
Export PDF... is only on the Actions menu, and Save As is the Windows file dialog that Avalonia's
StorageProvider opens. Events go to `%TEMP%\cardiosys\avalonia-events.jsonl`.

Switches:

| Switch | Effect |
|---|---|
| `--no-ids` | no AutomationId on any control |
| `--rows 20000` | 19,970 filler rows plus the 30 procedures, spread out; Search reports "Found at row N" and the row must be scrolled into view and clicked. Avalonia's DataGrid peer has no Grid, SelectionItem or ItemContainer pattern, so the robot uses the mouse wheel. |
| `--ecg` | a drawn Lead II strip with no automation peer on the Reports tab; export is refused until it has been clicked |
| `--chaos P --seed N --fast --data FILE` | as in the other CardioSys builds |

## Build

Needs the .NET 10 SDK. Avalonia 12.2.1 and Avalonia.Controls.DataGrid come from NuGet.

```powershell
$env:DOTNET_CLI_TELEMETRY_OPTOUT = "1"
cd stress\avalonia
dotnet build -c Release
```

The exe is `bin\Release\net10.0\CardioSysAvalonia.exe`.

## Run

```powershell
Rscript stress/run_stress.R avalonia 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R avalonia-noids 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R avalonia-20k 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R avalonia-ecg 9 --direct --fast --chaos 0.2 --seed 11
```
