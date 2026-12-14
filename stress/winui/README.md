# CardioSys, WinUI 3

CardioSys in WinUI 3 (Windows App SDK), built from `dotnet new winui-navview`. The record view
is a TabView, and the in-app warnings ("No procedure found", "Record not filled", "Unsigned
report") are ContentDialogs. The session warning and Save As are native. Events go to
`%TEMP%\cardiosys\winui-events.jsonl`.

Two builds of the same source:

| Build | How it starts | Switches from |
|---|---|---|
| packaged (`winui`) | `explorer.exe shell:AppsFolder\<PackageFamilyName>!App` | `%TEMP%\cardiosys\winui-options.txt` |
| unpackaged (`winui-unpackaged`) | `build\unpackaged\CardioSysWinUI.exe --chaos ...` | the command line |

## Build

Needs the .NET 10 SDK. The project targets `net10.0-windows10.0.26100.0`, and the Windows App
SDK 2.7.2 and the winapp build tools come from NuGet. Developer Mode must be on for the
packaged build, which is registered as a loose layout.

```powershell
$env:DOTNET_CLI_TELEMETRY_OPTOUT = "1"
$env:WINAPP_CLI_TELEMETRY_OPTOUT = "1"
cd stress\winui\CardioSysWinUI

# Packaged: build, register for the current user, do not launch.
dotnet run -p:WinAppRunNoLaunch=true -p:WinAppRunDevTools=off

# Unpackaged, self-contained (about 280 MB, ignored by git).
dotnet publish -c Release -r win-x64 -p:WindowsPackageType=None -p:WindowsAppSDKSelfContained=true -p:SelfContained=true -p:WinAppRunDevTools=off -o ..\build\unpackaged
```

Remove the registration when you're done:

```powershell
Get-AppxPackage CardioSysWinUI | Remove-AppxPackage
```

## Run

```powershell
Rscript stress/run_stress.R winui 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R winui-unpackaged 9 --direct --fast --chaos 0.2 --seed 11
```
