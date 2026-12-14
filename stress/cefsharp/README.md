# CardioSys, CefSharp (WinForms and WPF)

The Electron renderer page (`../electron/renderer/`) hosted in CefSharp 158 (Chromium 158) on
.NET 10, once in the WinForms control and once in the WPF control. The page is served from
`https://cardiosys.app/` by a scheme handler, and talks to the host through
`CefSharp.PostMessage`. The host shows the session warning as a MessageBox, runs the native
Save As, writes the PDF, and shows "Saved <file>" in its status bar. Events go to
`%TEMP%\cardiosys\cefforms-events.jsonl` or `cefwpf-events.jsonl`.

| Folder | Control | How Chromium draws |
|---|---|---|
| `forms/` | `CefSharp.WinForms.NETCore` | in a child window (`Chrome_WidgetWin_0`); the page is in UIA |
| `wpf/` | `CefSharp.Wpf.NETCore` | offscreen into a WPF bitmap; UIA sees one Image |

Switches (both hosts):

| Switch | Effect |
|---|---|
| `--cdp-port N` | sets `CefSettings.RemoteDebuggingPort` (unset by default, as a vendor would ship it) |
| `--a11y` | adds `--force-renderer-accessibility` |
| `--chaos P`, `--seed N`, `--fast`, `--data FILE` | as in [../DESIGN.md](../DESIGN.md) |

## Build

Needs the .NET 10 SDK; CefSharp comes from NuGet.

```powershell
$env:DOTNET_CLI_TELEMETRY_OPTOUT = "1"
dotnet build -c Release stress\cefsharp\forms\CardioSysCefForms.csproj
dotnet build -c Release stress\cefsharp\wpf\CardioSysCefWpf.csproj
```

The exes land in `bin\Release\net10.0-windows\` (ignored by git).

## Run

```powershell
Rscript stress/run_stress.R cefforms-cdp 9 --direct --fast --chaos 0.2 --seed 11
```

Variants: `cefforms-cdp`, `cefforms-cdp-a11y`, `cefforms`, `cefforms-a11y`, and the same four
for `cefwpf`. The `-cdp` variants start the host with `--cdp-port 9237` (WinForms) or `9238`
(WPF). The adapter ([../R/cefsharp.R](../R/cefsharp.R)) is not told which variant it has: it
looks for a listening port that answers `/json/version`, then for the page in UIA, and falls
back to OCR and `SendInput`.
