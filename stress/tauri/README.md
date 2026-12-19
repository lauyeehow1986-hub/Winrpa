# CardioSys, Tauri 2

CardioSys as a Tauri 2 release build: the Electron renderer
([../electron/renderer](../electron/renderer)) embedded in a Rust host
([src/main.rs](src/main.rs)) and shown in the system WebView2. It is a synthetic test target
for winrpa, not medical software.

## Build

Needs Rust (stable, MSVC) and the Tauri CLI (`cargo install tauri-cli --version "^2"`).

```powershell
cd stress/tauri
cargo tauri build --no-bundle
```

The exe is `target/release/cardiosys-tauri.exe` (about 9 MB). `--no-bundle` skips the MSI and
NSIS installers. The page is compiled into the exe, so the build does not need the Electron
folder at run time. The first build fetches about 385 crates.

## What the app shows the robot

- **Host process `cardiosys-tauri.exe`, page in `msedgewebview2.exe`.** The window class is
  `Tauri Window`. It is titled "CardioSys — Sign in", then "CardioSys — Tauri" after login.
  Tauri does not copy `document.title` to the window, so the page's bridge sends each new
  title to the host.
- **The same DOM as the Electron build** (same ids and classes, random ids on the tabs, Home and
  modal buttons). `window.cis` is an initialization script that calls the Rust commands with
  `__TAURI_INTERNALS__.invoke`. The page's own CSP blocks Tauri's IPC fetch, so Tauri falls back
  to `postMessage`.
- **Native dialogs come from `tauri-plugin-dialog`:** the session warning and the login failure
  are TaskDialogs, and Save As is the common file dialog. Both are `#32770` windows owned by the
  host. "No procedure found", "Record not filled" and "Unsigned report" are the page's own modal.
- **No DevTools in a release build**, unless `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS` is in the
  host's environment. WebView2 reads it at start-up, whoever built the app. The runner sets it
  for the child only, through `rpa_launch(env =)`.
- **Port 0** makes Chromium pick a free port and write it to
  `%LOCALAPPDATA%\app.cardiosys.tauri\EBWebView\DevToolsActivePort`. A fixed port leaves no file.
- **Port collision.** If something already listens on 127.0.0.1:9240, WebView2 listens on
  [::1]:9240 instead and reports nothing. A client that dials 127.0.0.1 then reaches the other
  process. The adapter checks both loopback addresses for the app's page
  (`http://tauri.localhost/`).

Options: `--chaos P` (0 to 1, default 0.2), `--seed N`, `--fast`, `--data path/to/procedures.csv`.
Events go to `%TEMP%\cardiosys\tauri-events.jsonl`.

## Runner variants

| Variant | Environment given to the app | How the page is driven |
|---|---|---|
| `tauri` | `--remote-debugging-port=9240` | CDP (127.0.0.1:9240), native dialogs through UIA |
| `tauri-port0` | `--remote-debugging-port=0` | CDP on the port read from DevToolsActivePort |
| `tauri-busy` | `--remote-debugging-port=9240`, while a PowerShell process holds 127.0.0.1:9240 | CDP on [::1]:9240 |
| `tauri-uia` | nothing | UIA and the mouse only |

```powershell
Rscript stress/run_stress.R tauri 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R tauri-port0 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R tauri-busy 9 --direct --fast --chaos 0.2 --seed 11
Rscript stress/run_stress.R tauri-uia 9 --direct --fast --chaos 0.2 --seed 11
```
