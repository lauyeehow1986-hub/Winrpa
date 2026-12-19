# CardioSys, Neutralinojs

CardioSys as a Neutralinojs 6.11 release build: the Electron renderer
([../electron/renderer](../electron/renderer)) plus one script,
[cis-bridge.js](cis-bridge.js), served by the stock `neutralino` binary and shown in the
system WebView2. There is no host code of our own. It is a synthetic test target for winrpa,
not medical software.

## Build

Needs Node.js and the Neutralino CLI (`npm i -g @neutralinojs/neu`).

```powershell
cd stress/neutralino
./build.ps1            # or ./build.ps1 -Neu C:\path\to\neu.cmd for a local copy of the CLI
```

[build.ps1](build.ps1) copies the renderer to `resources/`, adds `js/neutralino.js` and
`cis-bridge.js` to its `index.html` before `app.js`, runs `neu update` (which fetches the
6.11.0 binaries into `bin/` and the client library into `resources/js/`), then
`neu build --release`. The app is `dist/cardiosys-neutralino/cardiosys-neutralino-win_x64.exe`
(about 2.5 MB) plus `resources.neu` beside it. `neu build` also writes the Linux and macOS
binaries there, unused here.

## What the app shows the robot

- **One process, `cardiosys-neutralino-win_x64.exe`, page in `msedgewebview2.exe`.** The window
  class is `Neutralinojs_webview`. It is titled "CardioSys — Sign in" (from
  [neutralino.config.json](neutralino.config.json)), then "CardioSys — Neutralino" after
  login. The binary does not copy `document.title` to the window, so the bridge calls
  `Neutralino.window.setTitle` on each change.
- **The same DOM as the Electron build**, served over HTTP by the binary itself on a random
  port: `http://127.0.0.1:<port>/`. `window.cis` is page script: it reads the CSV, writes the
  event log and the PDF, and shows the dialogs through Neutralino's native API (`os.*`,
  `filesystem.*`, `window.setTitle`, limited by `nativeAllowList`). Each call is a JSON message
  over a WebSocket to the same port, authorised by a one-time token.
- **Native dialogs:** the session warning and the login failure are MessageBox windows,
  and Save As is the common file dialog. All are `#32770` windows of the binary's
  process. The in-page modal is the same as in the other builds.
- **No DevTools of its own** (`enableInspector: false`), but WebView2 reads
  `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS` from the binary's environment, as it does for Tauri.

Options: `--chaos P` (0 to 1, default 0.2), `--seed N`, `--fast`, `--data path/to/procedures.csv`.
Events go to `%TEMP%\cardiosys\neutralino-events.jsonl`.

## Runner variants

| Variant | Environment given to the app | How the page is driven |
|---|---|---|
| `neutralino` | `--remote-debugging-port=9242` | CDP (127.0.0.1:9242), native dialogs through UIA |
| `neutralino-uia` | nothing | UIA and the mouse only |

```powershell
Rscript stress/run_stress.R neutralino 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R neutralino-uia 9 --direct --fast --chaos 0.2 --seed 11
```
