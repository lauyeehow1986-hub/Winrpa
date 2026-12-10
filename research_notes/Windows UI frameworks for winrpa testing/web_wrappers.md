# Lightweight web-wrapper desktop frameworks on Windows: how an RPA tool (winrpa: UIA + SendInput + CDP) can automate them (state as of Dec 2026)

Research date: 2026-12-11. "Local observation" means I measured it directly on the research machine (Windows 11 build 26300, WebView2 Runtime 158.0.4370.61) by reading process command lines and enumerating HWNDs (EnumWindows / EnumChildWindows / GetWindowThreadProcessId). It is first-hand evidence from one machine, not a published source.

## Q1. Can winrpa reach the DOM of a Tauri or WebView2 app over CDP the same way it does Electron? Exact mechanism and caveats

### Takeaway
Yes, and without rebuilding the app. Any WebView2 host (Tauri 2, Wails, Neutralino, WinForms/WPF/Win32) accepts `--remote-debugging-port=N` through the `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS` environment variable or through the `HKLM/HKCU\Software\Policies\Microsoft\Edge\WebView2\AdditionalBrowserArguments` registry policy. Playwright-style `connectOverCDP` then works. The mechanism differs from Electron in four ways that matter:
- the flag goes in an env var or registry value, not on the exe's command line;
- WebView2 apps share browser processes per user data folder;
- since Runtime 150 (July 2026), an elevated host ignores the env var and HKCU, so only HKLM or app code works;
- a `*` registry wildcard opens the same port in every WebView2 app on the machine, so the apps collide on that port.

These differences are enough to justify a separate WebView2 test target.

### Cited Findings
**How to switch CDP on**
- Playwright's official WebView2 guide: set `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=9222`, or pass the same flag in `CoreWebView2EnvironmentOptions.AdditionalBrowserArguments`. Then attach with `chromium.connectOverCDP('http://localhost:9222')` and use `browser.contexts()[0].pages()[0]`. — [Playwright WebView2 docs](https://playwright.dev/docs/webview2)
- Playwright's parallel-test fixture gives every worker its own `WEBVIEW2_USER_DATA_FOLDER` and a unique port (`10000 + workerIndex`). It waits for the app to print "WebView2 initialized", and on teardown runs `taskkill /pid <pid> /T /F` and deletes the user data folder. Without a separate folder per worker, instances "share the default folder and can interfere with each other." — [Playwright WebView2 docs](https://playwright.dev/docs/webview2)
- The WebView2 Win32 reference (`CreateCoreWebView2EnvironmentWithOptions`) lists the overrides that are checked at environment creation:
  - environment variables: `WEBVIEW2_BROWSER_EXECUTABLE_FOLDER`, `WEBVIEW2_USER_DATA_FOLDER`, `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS`, `WEBVIEW2_CHANNEL_SEARCH_KIND`, `WEBVIEW2_RELEASE_CHANNELS`;
  - additional browser arguments from an env var or the registry are **appended** to whatever the app passes in code;
  - registry values sit under `[{Root}]\Software\Policies\Microsoft\Edge\WebView2\{BrowserExecutableFolder|ChannelSearchKind|ReleaseChannels|AdditionalBrowserArguments|UserDataFolder}`, with the value name `"{AppId}"`;
  - Root is checked HKLM first, then HKCU. AppId is the process's Application User Model ID, then the exe name, then `*`;
  - "A registry setting with `*` as the value name will apply to all WebView2 apps, and cannot be used for the `userDataFolder` option."

  — [Microsoft Learn, WebView2 Win32 Globals (SDK 1.0.4370.26, updated 2026-11-22)](https://learn.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/webview2-idl)
- The same reference describes two related variables:
  - `WEBVIEW2_PIPE_FOR_SCRIPT_DEBUGGER` makes WebView2 announce each new WebView on `\\.\pipe\WebView2\Debugger\{app_name}\{pipe_name}` with the same JSON as the `/json` target list. It needs `--remote-debugging-port` set via `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS`.
  - `WEBVIEW2_WAIT_FOR_SCRIPT_DEBUGGER` pauses each WebView on launch until `Runtime.runIfWaitingForDebugger`.
  - Microsoft's warning: content "may [be] exposed to 3rd party apps such as debuggers."

  — [Microsoft Learn, WebView2 Win32 Globals](https://learn.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/webview2-idl)
- WebView2 creation fails with `HRESULT_FROM_WIN32(ERROR_INVALID_STATE)` if the options don't match those of WebViews already running in the shared browser process. A second `CoreWebView2Environment` on the same user data folder with different options "will fail to create WebView2 objects", whether in the same process or a different one. — [Win32 Globals](https://learn.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/webview2-idl); [WebView2 process model](https://learn.microsoft.com/en-us/microsoft-edge/webview2/concepts/process-model)

**Caveats found in bug reports**
- **Elevation (new in 2026):** On WebView2 Runtime 150.0.4078.65, `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=9527` stopped working (no response from `/json/version`). Microsoft (Jul 10, 2026) said Runtime 150 hardening means WebView2 "ignores command-line switch overrides and HKCU policy values when read from an elevated process". Only `HKLM\Software\Policies\Microsoft\Edge\WebView2\AdditionalBrowserArguments` and the in-code `CoreWebView2EnvironmentOptions.AdditionalBrowserArguments` are honored. The issue was closed on that guidance; downstream CI projects moved to HKLM policy or de-elevated their test runners. — [WebView2Feedback #5645](https://github.com/MicrosoftEdge/WebView2Feedback/issues/5645)
- **Port collisions and the `*` wildcard:** A `*` registry value made every WebView2 app on the box (the reporter suspected Outlook's Widgets and Visual Studio) open port 9222. The result:
  - IPv4 `127.0.0.1:9222` and IPv6 `[::1]:9222` were owned by different PIDs, so `localhost` and `127.0.0.1` returned different apps' targets;
  - a newly started app didn't appear at all;
  - `SystemInfo.getProcessInfo` didn't help map targets to processes.

  Microsoft's advice: name the registry value after the specific exe. Microsoft also advised against the env var because "it affects every app that sees it", and suggested launching with `--edge-webview-switches=--remote-debugging-port=9222`. (Jul 2024, Runtime 126.) — [WebView2Feedback #4709](https://github.com/MicrosoftEdge/WebView2Feedback/issues/4709)
- SmartBear TestComplete's docs say passing `--remote-debugging-port` directly to a WebView2 host exe does not work; the flag must be wrapped as `--edge-webview-switches=...` or delivered by env var or registry. — [SmartBear TestComplete: Testing WebView2 Applications](https://support.smartbear.com/testcomplete/docs/app-testing/web/webview-two/about.html)
- Microsoft's VS Code debugging guide notes that only one WebView2 control can hold the CDP port at a time, and that the port is shared by all WebView2 controls in a process. — [Microsoft Learn: Debug WebView2 apps with VS Code](https://learn.microsoft.com/microsoft-edge/webview2/how-to/debug-visual-studio-code) (as summarized by search; not re-fetched)
- **WinUI 2 / UWP and Store-signed apps** use a different route: `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--enable-features=msEdgeDevToolsWdpRemoteDebugging`, plus Developer Mode, Device Portal (e.g. `http://localhost:50080/msedge`) and "Remote Tools for Microsoft Edge". The variable must be set before the `CoreWebView2` is created. — [Microsoft Learn: Remote debugging desktop WebView2 WinUI 2 (UWP) apps, updated 2026-09-02](https://learn.microsoft.com/en-us/microsoft-edge/webview2/how-to/remote-debugging-desktop)

**Tauri release builds**
- Tauri 2 docs: "By default, the inspector is only enabled in development and debug builds unless you enable it with a Cargo feature" (`devtools`). The debug page doesn't mention WebView2 remote debugging or `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS`. — [Tauri 2: Debug](https://v2.tauri.app/develop/debug/)
- A third-party Tauri skill/guide says remote CDP on Windows works through `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS` set before launch, and that macOS WKWebView has no CDP equivalent. — [stuffbucket Tauri debug guide (secondary)](https://stuffbucket.github.io/skills/catalog/tauri-debug-test-devtools-production/)
- The community crate `tauri-plugin-playwright` 0.3.0 says Playwright's CDP path works only with WebView2 on Windows, and embeds its own control server for the other platforms. — [docs.rs tauri-plugin-playwright](https://docs.rs/crate/tauri-plugin-playwright/0.3.0/source/README.md)
- Tauri's `additionalBrowserArgs` config (Windows): wry adds `--disable-features=msWebOOUI,msPdfOOUI,msSmartScreenProtection` by default, and setting `additionalBrowserArgs` replaces those defaults. (v1 config docs; I found no v2 reference entry.) — [Tauri v1 config reference](https://v1.tauri.app/v1/api/config/)

**Edge itself (relevant to PWAs)**
- From Chrome 136, `--remote-debugging-port`/`--remote-debugging-pipe` "will no longer be respected when attempting to debug the default Chrome data directory". They need `--user-data-dir` pointing to a non-default folder. The motivation was cookie theft that bypassed App-Bound Encryption. — [Chrome for Developers blog: Changes to remote debugging switches](https://developer.chrome.com/blog/remote-debugging-port)

### Inferences
- **The Tauri `devtools` Cargo feature is very likely irrelevant to CDP.** It controls the in-app inspector (F12/context menu), whereas the env var and registry flags are read by the WebView2 loader before the app's code runs, and are appended to whatever the app passes. So a stock Tauri 2 release build should expose CDP when launched with the env var. I found no source that tests this exact combination, so winrpa should test it (see Gaps).
- **Recommended winrpa recipe for WebView2 apps:**
  1. Launch the host exe with `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=<free port>` in the child's environment only, never set machine-wide.
  2. Set `WEBVIEW2_USER_DATA_FOLDER=<fresh temp dir>` when you can. This avoids the `ERROR_INVALID_STATE` failure when the user's normal copy of the app is already running with different options. Be aware that a fresh folder also means no saved login.
  3. Poll `http://127.0.0.1:<port>/json/version` and do **not** rely on `localhost`, because of the IPv4/IPv6 split in #4709.
  4. If the host runs elevated (common for healthcare and device software), fall back to a per-exe value under `HKLM\Software\Policies\Microsoft\Edge\WebView2\AdditionalBrowserArguments` (needs admin), and never use `*`.
- **Difference from Electron:** an Electron exe takes `--remote-debugging-port` on its own command line. A WebView2 host exe usually ignores unknown arguments, and any WebView2 browser process already running for that user data folder (for example, the user's own instance of new Outlook or Teams) means the new flags are not applied. Winrpa should detect "port never opened" and report the likely cause (existing instance, elevation, or option mismatch).
- **Tauri apps are single-instance with their own user data folder** under `%LOCALAPPDATA%\<identifier>\EBWebView` (from memory, not verified this session). If the app is already running, the launch will hand off to the existing process and CDP will not appear.

### Gaps
- No primary source confirms whether `CoreWebView2Settings.AreDevToolsEnabled = false` (which Tauri release builds and many enterprise apps set) blocks the `--remote-debugging-port` endpoint. A community PR said the setting does not stop F12 handled natively; nothing addresses CDP. Needs a hands-on test.
- I found no Tauri 2 GitHub issue reporting CDP failing on release builds, and no official Tauri 2 doc that mentions `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS`.
- Whether any Edge/WebView2 enterprise policy (e.g. a WebView2 counterpart of Edge's `RemoteDebuggingAllowed`/`DeveloperToolsAvailability`) blocks the port for WebView2 apps was not confirmed.
- tauri-driver (WebDriver via msedgedriver) was not researched in detail this session.

## Q2. Without CDP, how good is the UIA tree of WebView2/CEF content, and does it need renderer accessibility switched on?

### Takeaway
WebView2 content is exposed to UIA by the WebView2 browser process (`msedgewebview2.exe`) through `Chrome_WidgetWin_0` / `Chrome_RenderWidgetHostHWND` children. Since Chromium 138 that path is **native UIA by default**, not the older MSAA/IA2 bridge. The tree is built lazily: renderer accessibility switches on when a UIA or accessibility client first queries it, so the first walk can come back nearly empty. Forcing accessibility on (`--force-renderer-accessibility` via the same additional-arguments route) or doing a "warm-up" query is the standard mitigation. Expect the tree to be shallower or less reliable than CDP and to show focus/activation quirks.

### Cited Findings
- From Chrome 138, Chromium-based browsers on Windows enable native UI Automation support by default; before that, the accessibility layer was MSAA/IA2 with a UIA emulation layer on top. — [Chrome for Developers: Native UI Automation for Windows in Chromium](https://developer.chrome.com/blog/windows-uia-support-update); [Chromium docs: UI Automation](https://chromium.googlesource.com/chromium/src/+/HEAD/docs/accessibility/browser/uiautomation.md) (via search summary)
- **Tauri issue #15624** (filed 2026-06-22; Tauri 2.x, wry 0.55.1, WebView2/Edge 149, Windows 11) gives a reporter-measured hierarchy:

  | Level | Window class | Owner process | Accessibility role |
  |---|---|---|---|
  | Host top-level | `Tauri Window` (tao) | app | no UIA provider |
  | WebView container | `Chrome_WidgetWin_1` (wry) | app | no UIA provider; reported as the content fragment root's parent |
  | WebView2 host | `Chrome_WidgetWin_0` | msedgewebview2.exe | answers `WM_GETOBJECT` |
  | Render widget | `Chrome_RenderWidgetHostHWND` | msedgewebview2.exe | the live web-content UIA/IA2 provider |

  What the issue showed:
  - After Alt+Tab away and back, screen readers and Voice Access went silent, and Tab didn't enter the web content until the user clicked in it.
  - The cause was app-side focus handling in wry, fixed by PR #15625 (closed 2026-07-22), which re-focuses the last-focused webview on window activation.
  - The reporter's interim workaround forced the legacy IA2/MSAA path with WebView2 `--disable-features=UiaProvider`.

  — [tauri-apps/tauri #15624](https://github.com/tauri-apps/tauri/issues/15624)
- WebView2 exposes `ICoreWebView2Environment4::GetAutomationProviderForWindow` (since SDK 1.0.774.44), which hosts use to return the WebView's UIA provider for a window handle. — [Microsoft Learn ICoreWebView2Environment4](https://learn.microsoft.com/ru-ru/microsoft-edge/webview2/reference/win32/icorewebview2environment4) (via search summary)
- Microsoft's winappCli PR #1101 fixed `winapp ui` hanging on WinUI 3 apps containing a WebView2. It notes that WebView2 web content usually appears once, under whichever parent the tree walk reaches first, and that Windows UIA doesn't always report a tree for these apps. — [microsoft/winappCli PR #1101](https://github.com/microsoft/winappCli/pull/1101) (via search summary)
- An open-source Windows automation MCP added "Chromium, Electron and WebView2 accessibility warm-up, frameworkId, and forceAccessibility on launch". This shows other automation authors needed explicit warm-up. — [WindowsAppManagerMcp PR #6](https://github.com/mortenbrudvik/WindowsAppManagerMcp/pull/6) (via search summary; lead, not confirmation)
- A Stack Overflow report (via an archive mirror) says tools see the content window as "Chrome Legacy Window", and content elements appear only after the tree is rebuilt, e.g. after a click. That is consistent with lazy activation. — [archived SO question 64219739](https://kaweah.freedombox.rocks/kiwix/stackoverflow.com_en_all_2023-11/questions/64219739/initialize-uiautomation-tree-from-an-element-whose-classname-is-chrome-renderw) (older, pre-2024)
- NVDA historically blocked UIA for the `Chrome_RenderWidgetHostHWND` class and preferred IA2. That predates Chromium 138. — [nvaccess/nvda #19276](https://github.com/nvaccess/nvda/issues/19276) (via search summary)
- Chromium's `legacy_render_widget_host_win.cc` creates a `WS_CHILDWINDOW` with title "Chrome Legacy Window" (class `Chrome_RenderWidgetHostHWND`) for accessibility and input routing. — [Chromium source](https://chromium.googlesource.com/chromium/src/+/HEAD/content/browser/renderer_host/legacy_render_widget_host_win.cc)
- **CEF:** Ranorex's CEF guide says CEF apps should be tested by enabling the remote debugging port in the app's source. Its general point is that CEF UIA coverage depends on how the embedder enabled accessibility. — [Ranorex: Testing of CEF applications](https://support.ranorex.com/hc/en-us/articles/38109814552465-Testing-of-CEF-Applications)

### Inferences
- **For winrpa:**
  - When CDP isn't possible, start the WebView2 app with `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--force-renderer-accessibility`. This can be combined with the port flag in one string.
  - Otherwise, send a `WM_GETOBJECT`/UIA `ElementFromHandle` to the `Chrome_RenderWidgetHostHWND` and re-query after a short delay.
- Because the web-content subtree hangs off an `msedgewebview2.exe`-owned HWND, any UIA search that is scoped by ProcessId (condition `ProcessIdProperty == host PID`) will **miss all web content**. Scope by window subtree instead.
- CEF apps (CefSharp etc.) are the weakest UIA target. Their accessibility is often off unless the embedder passes `force-renderer-accessibility` or a screen reader is detected, and unlike WebView2 there is no env-var/registry route to inject the flag (see Q5).

### Gaps
- I did not find Microsoft documentation that explicitly says WebView2 turns renderer accessibility on lazily when a UIA client is detected. The behavior is inferred from Chromium design and the reports above.
- No measured comparison of UIA tree completeness between WebView2 and Electron.

## Q3. Process tree: who owns the visible HWND, and what does WindowFromPoint return over WebView2 content?

### Takeaway
In windowed WebView2 hosting, the app's own process owns the top-level frame (and for Tauri a `Chrome_WidgetWin_1` container). The HWNDs that actually cover the web content belong to the **WebView2 browser process** (`msedgewebview2.exe`, launched as a child of the host and tagged `--embedded-browser-webview=1 --webview-exe-name=<host>.exe`): these are `Chrome_WidgetWin_0` and below it `Chrome_RenderWidgetHostHWND`. They are re-parented across processes into the host's window. So `WindowFromPoint` over the web area returns an HWND whose `GetWindowThreadProcessId` is the msedgewebview2 browser PID, not the host PID. Renderer processes own no windows. A PID-equality "click lands on another app's window" guard will therefore **falsely reject** every click into WebView2 content. Electron does not have this problem because its browser process is the app exe.

### Cited Findings
- Tauri #15624 table (reporter-measured): `Chrome_WidgetWin_0` and `Chrome_RenderWidgetHostHWND` are owned by msedgewebview2.exe, under app-owned `Tauri Window` → `Chrome_WidgetWin_1`. — [tauri-apps/tauri #15624](https://github.com/tauri-apps/tauri/issues/15624)
- A WebView2 process group is one browser process, one or more renderers, and helpers (GPU, audio, network, storage). It is tied to one user data folder, and several apps sharing a user data folder share the group. "There's only a single, specific browser process in a WebView2 process group." — [Microsoft Learn: Process model for WebView2 apps (updated 2026-06-12)](https://learn.microsoft.com/en-us/microsoft-edge/webview2/concepts/process-model)
- **Local observation (2026-12-11), new Teams:**
  - `ms-teams.exe` (PID 19952) is the parent of `msedgewebview2.exe` PID 20332, whose command line is `--embedded-browser-webview=1 --webview-exe-name=ms-teams.exe ...`.
  - Its children are a crashpad handler, a GPU process, network/storage/audio utilities and a renderer, all `msedgewebview2.exe` with the browser PID as parent.
  - The WebView2 browser process (20332) owns its own `Chrome_WidgetWin_0` top-level windows.
  - Windows Search (`SearchHost.exe` 14340) has the same structure (`msedgewebview2.exe` 17072, `--webview-exe-name=SearchHost.exe`).
  - Runtime path: `C:\Program Files (x86)\Microsoft\EdgeWebView\Application\158.0.4370.61\msedgewebview2.exe`.

  — local observation (Win32_Process query)
- **Local observation, Electron for comparison:** an Electron app (claude.exe, browser PID 21524) owns its `Chrome_WidgetWin_1` top-level windows. The only cross-process child windows found machine-wide were `Intermediate D3D Window` children owned by the **GPU process** (another claude.exe PID, 19944), and one of them was flagged visible. The new Microsoft Copilot app (`copilotapp.exe`) showed the same pattern. — local observation (EnumChildWindows with PID comparison)
- **Local observation, Copilot app:** the current Microsoft Copilot app is **not WebView2**. It is a bundled Chromium/Edge build: `copilotapp.exe` processes with `--type=renderer`, `--type=gpu-process`, etc. and their own `--user-data-dir`, under `C:\Program Files (x86)\Microsoft\Copilot\Application\`. — local observation
- Chromium's legacy child window is created with `WS_CHILDWINDOW` under the parent widget. — [Chromium legacy_render_widget_host_win.cc](https://chromium.googlesource.com/chromium/src/+/HEAD/content/browser/renderer_host/legacy_render_widget_host_win.cc)
- WebView2 also supports "visual hosting" (`CoreWebView2CompositionController`), where content is output to a DirectComposition visual inside the host's window rather than a child HWND. — [Microsoft Learn: Windowed vs visual hosting](https://learn.microsoft.com/en-au/Microsoft-edge/webview2/concepts/windowed-vs-visual-hosting) (via search summary)

### Inferences
- **Fix for winrpa's hit-test guard (commit a41c2d0 "stop mouse clicks that would land on another app's window"):**
  - Compare `GetAncestor(WindowFromPoint(pt), GA_ROOT)` with the target top-level HWND rather than comparing PIDs.
  - Or accept a PID if it is a descendant of the target process (msedgewebview2 browser PID whose parent is the host, or whose command line has `--webview-exe-name=<host exe>`).
  - The same allowance covers Electron/Chromium GPU-process `Intermediate D3D Window` children and CEF's subprocess windows.
- **Visual-hosted WebView2** (WinUI 3 apps, some composition hosts) probably has no msedgewebview2-owned child HWND, so `WindowFromPoint` would return the host's HWND. Both modes need a test.
- **SendInput clicks land correctly in either case**, since the cross-process child receives the input. Only the safety check and any `PostMessage`-based click path need to understand the ownership split. `PostMessage` to the host HWND will not reach web content; it must target the `Chrome_RenderWidgetHostHWND`.
- **Shared runtime:** several apps can share one msedgewebview2 process group (same user data folder), and the browser PID is a child of whichever host started first. So "descendant of host" is the more reliable signal than "msedgewebview2 exists".

### Gaps
- I could not capture a live `WindowFromPoint` result over visible WebView2 content this session. Teams was minimized to the tray, and I did not build a test host. The ownership chain rests on the Tauri #15624 measurement plus my partial local observation, so it should be verified in winrpa's own test harness.
- Visual-hosting HWND structure is not documented in the sources I reached.

## Q4. How common are these frameworks in enterprise/healthcare software today?

### Takeaway
WebView2 is now embedded in mainstream Microsoft software:
- new Outlook for Windows and the new Teams client are WebView2 hosts;
- Windows Search runs WebView2;
- per secondary sources, Office apps embed it for add-ins and panes.

Any enterprise desktop (including hospitals on M365) already runs WebView2 apps. Microsoft's own newest app (Copilot) instead ships a bundled Chromium. I found no reliable statistics on Tauri, Wails or Neutralino adoption in healthcare. CEF/CefSharp and legacy MSHTML WebBrowser controls remain common in older enterprise and clinical .NET/Delphi apps, though that is not quantified.

### Cited Findings
- Microsoft: new Outlook is "inspired by the Outlook web experience" and runs "within a streamlined Native Windows Integration Component that utilizes WebView2". — [Microsoft Learn: Overview of the new Outlook for Windows](https://learn.microsoft.com/en-us/microsoft-365-apps/outlook/overview-new-outlook-windows) (via search summary)
- The new Teams client is a WebView2 host: `ms-teams.exe` spawns `msedgewebview2.exe --webview-exe-name=ms-teams.exe`. — local observation 2026-12-11
- A Petri article says Office apps and the new Teams client use WebView2. This is secondary commentary. — [Petri: Outlook for Windows vs classic](https://petri.com/podcast/outlook-for-windows-vs-classic/)
- Electrobun (a Bun-based Electron alternative) uses the OS webview by default (WebView2 on Windows) and can optionally bundle CEF. On Windows, `<electrobun-webview>` masks and input passthrough require CEF. — [Electrobun docs: Bundling CEF](https://blackboard.sh/electrobun/docs/apis/bundling-cef); [Electrobun compatibility](https://blackboard.sh/electrobun/docs/guides/compatability)
- Electron's own blog compares Electron with WebView2, which signals that vendors evaluate WebView2 as the lighter alternative. — [Electron blog: Electron and WebView2](https://electronjs.org/blog/webview2) (not fetched; title only)
- Commercial RPA/test vendors document dedicated WebView2 and CEF support: SmartBear TestComplete has a "Testing WebView2 Applications" section, and Ranorex has "Testing of CEF applications". — [SmartBear](https://support.smartbear.com/testcomplete/docs/app-testing/web/webview-two/about.html); [Ranorex](https://support.ranorex.com/hc/en-us/articles/38109814552465-Testing-of-CEF-Applications)

### Inferences
- **For a healthcare RPA tool, the priority order of web-wrapper targets** is probably:
  1. WebView2 hosts (Microsoft 365 apps, plus .NET WinForms/WPF line-of-business apps migrating off the IE WebBrowser control, since WebView2 is Microsoft's stated replacement);
  2. CEF/CefSharp (many vendor clinical viewers and older kiosks);
  3. legacy MSHTML;
  4. Tauri/Wails/Neutralino, which are rare in regulated vendor software today.

  This ranking is a judgment, not sourced.

### Gaps
- No market-share data found for Tauri/Wails/Neutralino/NW.js/CEF in enterprise or healthcare.
- No sourced list of specific healthcare vendors that moved from Electron to Tauri/WebView2.

## Q5. Framework-by-framework facts (engine, CDP at runtime, UIA, dialogs, process model, restrictions)

### Takeaway
Two broad groups, which should each be tested separately:
- **"WebView2 family":** Tauri 2, Wails, Neutralino, WinForms/WPF/Win32 hosts, Electrobun default. CDP is injectable by env var or registry, and content HWNDs are owned by msedgewebview2.exe.
- **"Bundled Chromium family":** Electron, NW.js, CEF/CefSharp, Electrobun+CEF, Edge PWAs. The app exe is the browser process. CDP comes from a command-line switch, if the embedder honours it.

CEF is the hard case: the switch often can't be injected from outside. MSHTML is a separate COM world.

### Cited Findings
**Tauri 2 (Rust, tao + wry)**
- Engine on Windows: WebView2.
- Inspector only in debug builds unless the `devtools` Cargo feature is enabled. — [Tauri 2 Debug](https://v2.tauri.app/develop/debug/)
- CDP via `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS`; Windows only. — [stuffbucket (secondary)](https://stuffbucket.github.io/skills/catalog/tauri-debug-test-devtools-production/); [tauri-plugin-playwright](https://docs.rs/crate/tauri-plugin-playwright/0.3.0/source/README.md)
- Window classes and ownership: see Q3. — [tauri #15624](https://github.com/tauri-apps/tauri/issues/15624)
- wry's default browser args disable `msWebOOUI,msPdfOOUI,msSmartScreenProtection`, and app-supplied `additionalBrowserArgs` replace them. — [Tauri v1 config](https://v1.tauri.app/v1/api/config/)

**Neutralinojs**
- Windows engine: WebView2.
- `modes.window.enableInspector` turns on the inspector. There is also an `openInspectorOnStartup` option.
- `modes.window.webviewArgs` passes additional browser arguments to WebView2 on Windows.
- A Sept 2025 issue reports that `enableInspector: true` always auto-opens DevTools.

— [Neutralino config docs](https://neutralino.js.org/docs/configuration/neutralino.config.json/); [neutralinojs #1463](https://github.com/neutralinojs/neutralinojs/issues/1463)

**Wails (Go)**
- Windows engine: WebView2.
- The v2 `-devtools` production build flag enables devtools (Ctrl/Cmd+Shift+F12, and F12 after #2915) but not the default context menu.
- I found no Wails-specific remote-debugging option, so the generic WebView2 env var/registry route applies.

— [Wails changelog](https://wails.io/changelog); [wails #2908](https://github.com/wailsapp/wails/issues/2908)

**WebView2 in WinForms/WPF/Win32**
- Covered in Q1–Q3. App code can add flags via `CoreWebView2EnvironmentOptions.AdditionalBrowserArguments`. External tools use the env var or registry.
- WinUI 2/UWP needs the Device Portal route.

— [Win32 Globals](https://learn.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/webview2-idl); [remote-debugging-desktop](https://learn.microsoft.com/en-us/microsoft-edge/webview2/how-to/remote-debugging-desktop)

**CEF / CefSharp**
- Engine: bundled Chromium (CEF).
- Remote debugging is set in code through `CefSettings.RemoteDebuggingPort` (1024–65535) or the `remote-debugging-port` switch passed to `Cef.Initialize`. — [CefSharp API docs](http://cefsharp.github.io/api/91.1.x/html/P_CefSharp_CefSettingsBase_RemoteDebuggingPort.htm); [CefSharp General Usage wiki](https://github.com/cefsharp/CefSharp/wiki/General-Usage)
- Ranorex: the command-line argument does not work for CefSharp apps; remote debugging must be enabled in the app's source. — [Ranorex CEF guide](https://support.ranorex.com/hc/en-us/articles/22467515213853-Testing-of-CEF-applications)
- From CefSharp 126.2.70 (CEF 126, Aug 2024), the DevTools page at the remote port loads blank even with `--remote-allow-origins`. In the maintainer's cefclient test, adding `--disable-chrome-runtime` (the Alloy bootstrap) made DevTools work again. Maintainer amaitland called it an upstream CEF issue; the CEF issue #3740 was marked WontFix. — [CefSharp discussion #4895](https://github.com/cefsharp/CefSharp/discussions/4895)

**NW.js**
- Engine: bundled Chromium + Node.
- DevTools are only in the **SDK flavor**; the docs recommend SDK for development and other (normal) flavors for production.
- `nw --remote-debugging-port=9222` exposes `http://localhost:9222/`.
- The bundled ChromeDriver can mismatch the NW.js version; the `nw-chromedriver` npm package works around it.

— [NW.js docs: Debugging with DevTools](https://nwjs.readthedocs.io/en/nw44/For%20Users/Debugging%20with%20DevTools/); [nw.js wiki](https://www.github.com/nwjs/nw.js/wiki/Debugging-with-devtools); [nw-chromedriver](https://npmjs.com/package/nw-chromedriver)

**Electrobun**
- Default is the system WebView2 on Windows; CEF can optionally be bundled and pinned per framework release.
- On Windows, native and CEF views can be mixed in one app.
- Renderer syntax differs between doc versions: `renderer="cef"`/`"system"` versus `"native"` with `defaultRenderer`.

— [Electrobun bundling CEF](https://blackboard.sh/electrobun/docs/apis/bundling-cef); [compatibility](https://blackboard.sh/electrobun/docs/guides/compatability)

**PWAs installed from Edge**
- Launched through `msedge_proxy.exe --profile-directory="Profile N" --app-id=<id> --app-url=...`, so they run inside the user's normal Edge browser process and profile. — [Microsoft Tech Community thread](https://techcommunity.microsoft.com/discussions/edgeinsiderdiscussions/pwas-fail-to-launch-on-my-woa-arm64-environment/4567637)
- Edge CDP docs: close all Edge instances, then start `msedge.exe --remote-debugging-port=9222`. — [Microsoft Edge DevTools Protocol](https://learn.microsoft.com/en-ie/microsoft-edge/devtools-protocol-chromium)
- Chrome 136+ ignores the port on the default profile and requires a non-default `--user-data-dir`. — [Chrome blog](https://developer.chrome.com/blog/remote-debugging-port)

**Legacy IE hosts (WebBrowser control / MSHTML)**
- Content window class `Internet Explorer_Server`.
- External DOM access works as follows:
  1. `RegisterWindowMessage("WM_HTML_GETOBJECT")`;
  2. `SendMessageTimeout` (with `SMTO_ABORTIFHUNG`) to that HWND;
  3. `ObjectFromLresult` (oleacc.dll) gives `IHTMLDocument2`.
- In-process, `IWebBrowser2::Document` QueryInterface gives `IHTMLDocument2/3`.
- Caveat: the document returned is not always the one expected (frames).

— [CodeGuru: Auto Testing Browser Control Applications](https://www.codeguru.com/network/auto-testing-browser-control-applications/); [CodeProject Q812167](https://www.codeproject.com:443/Questions/812167/can-I-get-a-similar-IHTMLDocument-interface-from-C); [Microsoft: Reusing the WebBrowser Control](https://learn.microsoft.com/id-id/previous-versions/windows/internet-explorer/ie-developer/platform-apis/aa752044(v=vs.85))

### Inferences (not directly sourced; flag before relying on them)
- **Dialogs, WebView2 family:**
  - `alert()`/`confirm()` inside WebView2 show a Chromium-drawn script dialog unless the host handles the `ScriptDialogOpening` event (WebView2 API). It is reachable by CDP `Page.handleJavaScriptDialog` and appears in UIA as a dialog, not a native `#32770` MessageBox.
  - Framework "native" dialog APIs call real Win32 dialogs from the **host** process: Tauri `plugin-dialog` (via the `rfd` crate), Wails `runtime.MessageDialog`/`SaveFileDialog`, Neutralino `os.showSaveDialog`/`showMessageBox`. These are native MessageBox/TaskDialog and `IFileSaveDialog`.
  - Web downloads in WebView2 go through the WebView2 download UI or a Save As dialog that is probably owned by msedgewebview2.exe, so a dialog-detection routine keyed on the host PID could miss it.
- **Dialogs, Electron/CEF/NW.js:** `dialog.showSaveDialog` and similar are native `IFileSaveDialog` from the browser process (same PID as the app exe). This makes them simpler than WebView2.
- **CEF without CDP:** winrpa's practical fallbacks are UIA (only if accessibility is on) or image/coordinate input. Treat CEF as "CDP only if the vendor enabled it".
- **MSHTML apps:** UIA sees `Internet Explorer_Server` with an MSAA-derived tree (the IE accessibility proxy). The IE COM route is far richer: full DOM, `fireEvent`, `.click()`. Supporting it in winrpa would need a small COM bridge, possible from R via a C helper or PowerShell. MSHTML is still present on Windows 11 even though the IE browser is retired.
- **PWAs:** a PWA window is an ordinary Edge window (`Chrome_WidgetWin_1`, msedge.exe). Automating it via CDP means relaunching Edge with a separate `--user-data-dir`, which loses the user's PWA install and login. In practice, UIA is the realistic route for user-installed PWAs.

### Gaps
- No primary source fetched for the WebView2 `ScriptDialogOpening` / download-dialog ownership details, or for Tauri plugin-dialog's backend. These come from prior knowledge.
- Whether Edge (as opposed to Chrome) enforces the Chrome 136 default-profile restriction on `--remote-debugging-port`, and whether the flag passes through `msedge_proxy.exe` to an installed PWA, is unconfirmed.
- No information found on whether NW.js normal-flavor builds expose `--remote-debugging-port` at all (sources conflict on whether the DevTools window opens empty or not at all).
- tauri-driver/msedgedriver WebDriver behavior with release Tauri builds was not researched.
