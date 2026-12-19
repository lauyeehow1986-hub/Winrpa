# CardioSys, Wails v3

CardioSys as a Wails v3 production build: the Electron renderer
([../electron/renderer](../electron/renderer)) embedded in a Go host ([main.go](main.go)) and
shown in the system WebView2. It is a synthetic test target for winrpa, not medical software.

## Build

Needs Go 1.26 or later. The `wails3` CLI is not needed for this build
(`go install github.com/wailsapp/wails/v3/cmd/wails3@v3.0.0` if you want it).

```powershell
cd stress/wails
Remove-Item -Recurse -Force frontend -ErrorAction SilentlyContinue
Copy-Item -Recurse ..\electron\renderer frontend
go build -tags production -trimpath -ldflags "-H windowsgui -s -w" -o build/cardiosys-wails.exe .
```

The exe is `build/cardiosys-wails.exe` (about 10 MB). The page is embedded in the exe, so it
does not need `frontend/` at run time. The first build fetches the Wails module (about 520 MB
of module cache).

## What the app shows the robot

- **Host process `cardiosys-wails.exe`, page in `msedgewebview2.exe`.** The window class is
  `WailsWebviewWindow`. It is titled "CardioSys — Sign in", then "CardioSys — Wails" after
  login. Wails does not copy `document.title` to the window, so the page's bridge sends each
  new title to the host.
- **The same DOM as the Electron build**, served from `http://wails.localhost/`. The host
  adds one script, `cis-bridge.js`, to the page before `app.js`. It defines `window.cis`,
  which calls the bound Go methods (`main.Cis.Find` and so on) with `Call.ByName` from
  `/wails/runtime.js`. Each call is a `fetch` POST to `/wails/runtime`, answered by the host
  from WebView2's WebResourceRequested event: no socket, no port.
- **Native dialogs are Wails' own:** the session warning and the login failure are
  MessageBox windows owned by the main window, and Save As is the common file dialog. All are
  `#32770` windows of the host process. "No procedure found", "Record not filled" and
  "Unsigned report" are the page's own modal.
- **No CDP from outside.** Wails' WebView2 loader sets `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS`
  (and the other `WEBVIEW2_*` variables) to empty in its own process before it creates the
  browser. That also stops the HKCU policy override, because WebView2 checks only whether the
  variable exists. A port given in the environment therefore never opens, in any Wails build.
  Only the app can ask for one, with `Options.Windows.AdditionalBrowserArgs`. This test build
  does so when it is started with `--remote-debugging-port N`, as a shipped debug switch would.

Options: `--chaos P` (0 to 1, default 0.2), `--seed N`, `--fast`, `--data path/to/procedures.csv`,
`--remote-debugging-port N`. Events go to `%TEMP%\cardiosys\wails-events.jsonl`.

## Runner variants

| Variant | How the app is started | How the page is driven |
|---|---|---|
| `wails` | `--remote-debugging-port 9241` (the app's own switch) | CDP (127.0.0.1:9241), native dialogs through UIA |
| `wails-uia` | `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=9241` in its environment | UIA and the mouse; the adapter records that nothing listens on 9241 |

```powershell
Rscript stress/run_stress.R wails 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R wails-uia 9 --direct --fast --chaos 0.2 --seed 11
```
