# CardioSys, .NET MAUI

CardioSys as two .NET MAUI 10 apps for Windows. Both are unpackaged (`WindowsPackageType=None`),
target only `net10.0-windows10.0.19041.0`, and share the data, event log and PDF code in
[shared/CardioCore.cs](shared/CardioCore.cs).

| App | Template | What it is | Runner variants |
|---|---|---|---|
| [CardioSysMaui](CardioSysMaui/CardioSys.cs) | `dotnet new maui` | native MAUI pages: WinUI 3 underneath, every control made by a MAUI handler | `maui`, `maui-noids`, `maui-20k` |
| [CardioSysMauiBlazor](CardioSysMauiBlazor/Components/CardioApp.razor) | `dotnet new maui-blazor` | a Razor component in a BlazorWebView (WebView2 inside the WinUI host) | `maui-blazor` (CDP), `maui-blazor-uia` (UIA only) |

What each app shows the robot:
- **One window, renamed in place.** Class `WinUIDesktopWin32WindowClass`, titled "CardioSys —
  Sign in", then "CardioSys — MAUI" or "CardioSys — MAUI Blazor" after login.
- **`DisplayAlertAsync` is a WinUI ContentDialog in the window:** a `Popup` in the window's
  own tree, not a `#32770`. The native app uses it for every warning. The Blazor app uses it
  for the session warning and the login failure; "No procedure found", "Record not filled" and
  "Unsigned report" are the page's own modal, so one window has two dialog systems.
- **AutomationId propagation.** It reaches Entries, Buttons, Labels, the CollectionView and
  toolbar items. It does not reach Layouts or a Border: the ids on the sign-in
  `VerticalStackLayout`, the search `HorizontalStackLayout` and the results `Border` are not in
  the UIA tree (the stack layout shows up as an unnamed `Custom` element with an empty
  AutomationId). `--no-ids` drops every id.
- **The record** is a TabbedPage pushed on a NavigationPage. Its tabs are NavigationView items,
  and the NavigationPage adds a Back button that pops the page without the app's Home logic.
  Home is an icon-only toolbar button. Export PDF... is in the command bar's "More" overflow.
- **`--rows 20000`** puts the procedures in a 20,000-row virtualising CollectionView, from row
  7,342 on, every 450 rows. Search reports "Found at row N".
- **The Blazor page has the Electron renderer's DOM** (same ids and classes, random ids on the
  tabs, Home and modal buttons). With `--cdp-port N` the app sets
  `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=N` before the web view starts.
- Save As is GetSaveFileNameW. The native app logs to `%TEMP%\cardiosys\maui-events.jsonl`, the
  Blazor app to `maui-blazor-events.jsonl`.

Switches: `--no-ids` and `--rows 20000` (native app), `--cdp-port N` (Blazor app), and the
usual `--chaos P --seed N --fast --data FILE`.

## Build

Needs the .NET 10 SDK with the `maui` workload. The MAUI, Windows App SDK and Win2D packages
come from NuGet. The output goes to `build/`, which git ignores.

```powershell
$env:DOTNET_CLI_TELEMETRY_OPTOUT = "1"
cd stress\maui\CardioSysMaui
dotnet publish -c Release -f net10.0-windows10.0.19041.0 -r win-x64 -p:WindowsPackageType=None -p:WindowsAppSDKSelfContained=true -p:SelfContained=true -o ..\build\maui

cd ..\CardioSysMauiBlazor
dotnet publish -c Release -f net10.0-windows10.0.19041.0 -r win-x64 -p:WindowsPackageType=None -p:WindowsAppSDKSelfContained=true -p:SelfContained=true -o ..\build\blazor
```

Restoring the Blazor app warns NU1903 about `Microsoft.Extensions.Validation` 10.0.0, which
the 10.0.0 template pulls in. CardioSys is a local test app with synthetic data, so the
warning was left as it is.

## Run

```powershell
Rscript stress/run_stress.R maui 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R maui-noids 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R maui-20k 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R maui-blazor 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R maui-blazor-uia 9 --direct --fast --chaos 0.2 --seed 11
```
