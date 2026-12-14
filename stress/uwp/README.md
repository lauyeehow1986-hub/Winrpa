# CardioSys — UWP

CardioSys as a UWP app (Windows.UI.Xaml) on modern .NET 10, not .NET Native. It runs in an
AppContainer with no capabilities, as a Store app would. Stress target `uwp` in
`../run_stress.R`, adapter `../R/uwp.R`.

What it puts in the robot's way:

- The top-level window is an `ApplicationFrameWindow` owned by **ApplicationFrameHost.exe**. The
  app's own `Windows.UI.Core.CoreWindow` is a child of it. Matching by title finds the frame; the
  app's PID is only on the CoreWindow.
- Launched by AUMID through the shell (`explorer.exe shell:AppsFolder\<PFN>!App`): no child
  process and no command line. The switches are read from `options.txt` in the package's
  `LocalState` folder, and the event log `uwp-events.jsonl` is written there too.
- Save As is a `FileSavePicker`. The dialog and its "already exists" prompt belong to
  **PickerHost.exe**, not to the app, and their titles can't be set.
- The session warning is a `MessageDialog`. It is a top-level `Shell_Dialog` window of the app's
  own process, outside the frame, and the CoreWindow is disabled until it is answered. "No match",
  "Incomplete record" and "Unsigned report" are `ContentDialog`s, drawn in a `Popup` inside the
  CoreWindow.
- Menu flyouts (Actions → Export PDF...) open in the frame's `PopupHost` window, not in the
  CoreWindow.
- Minimised, the app is suspended (`Application.Suspending`), and restored, it resumes. The app
  logs both events.

## Build

Needs Visual Studio 18 with the UWP workload (for the XAML compiler), so build it with VS's
MSBuild, not `dotnet build`:

```powershell
& "C:\Program Files\Microsoft Visual Studio\18\Community\MSBuild\Current\Bin\amd64\MSBuild.exe" stress\uwp\CardioSysUwp\CardioSysUwp.csproj -p:Configuration=Release -p:Platform=x64 -restore
```

The output folder `bin\x64\Release\net10.0-windows10.0.26100.0\win-x64\` is a complete,
self-contained loose layout: `AppxManifest.xml`, the .NET runtime, `Assets\` and
`data\procedures.csv`. The manifest depends on `Microsoft.VCLibs.140.00` (14.0.33519.0 or later).

## Register and remove

Registering a loose layout needs Developer Mode. It adds the package for the current user only:

```powershell
Add-AppxPackage -Register stress\uwp\CardioSysUwp\bin\x64\Release\net10.0-windows10.0.26100.0\win-x64\AppxManifest.xml
```

```powershell
Get-AppxPackage CardioSysUwp | Remove-AppxPackage
```

Removing the package also deletes its `LocalState` folder (options and event log).

## Run

```powershell
Rscript stress/run_stress.R uwp 9 --direct --fast --chaos 0.2 --seed 11
```

The account is the synthetic `cardio1` / `Test-1234`. The data is the synthetic
`stress/data/procedures.csv`, copied into the package.
