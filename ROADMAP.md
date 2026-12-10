<!-- Living review document: SWOT, gaps and phased fix roadmap. Phase A items are being fixed first. -->
# winrpa — SWOT, gaps and roadmap

## Context
winrpa (v0.1.1, about 13.4k LOC, C++17 via cpp11, Imports only rlang) is meant to be a modern
KeyboardSimulator for R with an RPA layer: record mouse and keyboard actions, turn them into R
code you can run again, then loop that code over CSV rows. The user also wants browser login
and download handled by the same package, so they don't have to bolt on chromote or selenider.

**The browser part is mostly there already.** `src/cdp_client.cpp` is a native Chrome DevTools
Protocol (CDP) client over WinHTTP WebSockets: launch/connect, CSS/XPath with ` >>> `
shadow/iframe piercing, trusted mouse input, insertText, network idle, file upload, screenshots,
and a DOM recorder (`R/recorder_web.R`). What's missing is the *glue*: one intermediate
representation (IR) for recordings, parameterisation and loops, downloads, persistent logins,
tabs and dialogs, and a recorder that handles flows crossing desktop and browser.


---

## SWOT

### Strengths
- **One native engine, no runtime deps.** UIA runs on a dedicated MTA COM worker
  (`src/mta_worker.cpp`). The browser runs over raw CDP (`src/cdp_client.cpp`) with its own JSON
  codec (`src/cdp_json.h`): no Java, Python, chromote, websocket or later. Good for locked-down
  corporate PCs.
- **Rich input layer.** unicode, scancode and paste typing modes; `secret = TRUE` masking;
  VirtualDesk multi-monitor coordinates; non-destructive clipboard transactions; PostMessage
  background clicks (`rpa_post_click`/`rpa_post_text`); global kill-switch (`Ctrl+Alt+F12`).
- **Recorders emit selectors, not coordinates.** The desktop recorder ranks selectors
  AutomationId → Name → ClassName (`pick_desktop_selector`, `R/recorder.R:89`), skips unstable
  GUID/numeric ids, folds typos, pairs double-clicks, redacts password fields, and filters out
  its own process. The web recorder ranks `#id` → data-testid → name → aria-label → href →
  nth-of-type and handles Shadow DOM and iframes.
- **Deterministic waits.** 50 ms polling with abort checks, a forensic dump on timeout
  (`options(winrpa.debug_dir)`), and CDP load and network-idle sequence counters.
- **Headless-testable.** `rpa_record_emit()` and `rpa_web_record_emit()` take events data.frames,
  so codegen tests run without a desktop. Non-Windows builds compile to stub errors.

### Weaknesses (verified in code)
| # | Issue | Where |
|---|---|---|
| W1 | **Clicked links replay twice.** `Page.frameNavigated` logs every top-level navigation, so a link click or form submit produces `rpa_web_click()` **and** `rpa_web_goto(url)`. Replay loads the page twice and can break POST/login result pages and one-time token URLs. | `src/cdp_client.cpp:725`, `R/recorder_web.R:672` |
| W2 | **Deep selectors break in `<select>` and Enter steps.** The recorder emits ` >>> ` selectors, but the JS for these steps uses `document.querySelector()`, which can't parse them. Enter is also dispatched as an *untrusted* synthetic `KeyboardEvent`. | `R/recorder_web.R:716-737` |
| W3 | **Drag replays as a click.** A drag becomes `rpa_mouse_move()` + `rpa_mouse_click()` at the destination. There is no press/hold/release primitive. | `R/recorder.R:880-906`, `R/actions.R:368` |
| W4 | **Codegen is string concatenation**, with no step model in between. Recordings can't be edited, parameterised, looped, re-targeted or round-tripped. | `rpa_record_emit`, `rpa_web_record_emit` |
| W5 | **Literal values are baked in.** Window titles include document names (`"Book1 - Excel"`) and typed text is a literal, so there's no route to a CSV loop. | `emit_window_if_needed`, `R/recorder.R:793` |
| W6 | **One secret for everything.** Every password field becomes `Sys.getenv("WINRPA_SECRET")`, so a flow with two logins can't work. | `R/recorder.R:975`, `R/recorder_web.R:702` |
| W7 | **No persistent logins.** Every launch gets a fresh temp `--user-data-dir`. There is no profile option and no cookie or storage-state save/load. | `src/cdp_client.cpp:1027` |
| W8 | **No downloads.** There's no `Browser.setDownloadBehavior` and no download progress events, so "login and download" can't be done reliably (headless downloads are dropped by default). | cdp_client |
| W9 | **No tabs, popups or JS dialogs.** A `target=_blank` or OAuth popup is lost. An `alert`/`confirm`/`beforeunload` dialog blocks every CDP call until timeout. | cdp_client (no `javascriptDialogOpening`, no target switching) |
| W10 | **Web actions don't auto-wait.** `rpa_web_click` doesn't check that the element is enabled, visible or unobscured, so scripts need a separate `wait_selector` before every action. There is no trusted key press (`Input.dispatchKeyEvent`), no `rpa_web_select`, and no text or role selectors. | `R/web.R:616` |
| W11 | **Desktop and web recorders are separate.** A flow like "download in Edge, then open in Excel" has to be stitched by hand. | — |
| W12 | **Engineering gaps.** No `.github/` CI, no R CMD check workflow, no retry/step wrapper or run log, and no web failure dump (the debug dump is desktop-only). | — |

### Opportunities
- **A single "flow" model** (steps as a data.frame/list) that both recorders write into. Codegen,
  parameterisation, CSV loops, retries and editing then all work from the same model.
- **Parameterisation.** `rpa_flow_parameterize(flow, c(name = "John", amount = "120"))` swaps
  literals for `row$name`. `rpa_flow_emit(flow, data = "input.csv")` wraps the script in
  `for (row in rpa_rows(csv)) { ... }` with per-row try/log/screenshot. This is the
  CSV-driven loop the user described.
- **Credentials from Windows Credential Manager** (`CredReadW`, native, no deps), e.g.
  `rpa_secret("bank-portal")`. This replaces the single env var.
- **Login-and-download as a first-class flow.** Persistent `profile =` directory,
  `rpa_web_cookies_save/load`, `rpa_web_download_dir()`, and
  `rpa_web_wait_download(pattern, timeout)` that returns the file path.
- **Electron apps over CDP.** Electron (Teams classic, VS Code, Slack, many internal tools)
  accepts `--remote-debugging-port`, so the existing CDP engine can drive its DOM directly. That
  is far more reliable than UIA, which Electron only exposes with
  `--force-renderer-accessibility`. Add `rpa_electron_launch(exe)` (no `--headless`, optional
  `--user-data-dir`).
- **Hybrid recorder.** When a desktop-recorder click lands in a Chromium window that winrpa
  launched, record it as a DOM step instead of a UIA step. One recording, two engines.
- **chromote/selenider.** Don't depend on them: they bring websocket, later and promises, and
  winrpa's no-deps engine is its selling point. Borrow selenider's *ideas*: lazy elements,
  auto-waiting actions, `expect_*` assertions. Optionally add a Suggests-only bridge
  `rpa_web_connect(port)` so a session started from chromote can be shared.
- **Fallbacks for apps with weak UIA** (Citrix, canvas apps): image-template click with an
  OpenCV-free normalised cross-correlation in C++, and an optional OCR hook.
- **Operability.** `rpa_schedule()` via `schtasks`, an RStudio addin / Shiny recorder panel, and
  an HTML run report.

### Threats
- **Browser policy.** Since version 136, Chrome refuses `--remote-debugging-port` on the default
  profile. Enterprise policies (`RemoteDebuggingAllowed`, `DeveloperToolsAvailability`) can block
  CDP entirely. Persistent profiles must use a dedicated directory, and the docs should name the
  policy.
- **Security software.** EDR/antivirus may flag low-level hooks and `SendInput`. The Windows
  lock screen and session 0 rule out unattended desktop runs; only headless CDP survives there.
- **Site defences.** MFA, CAPTCHA and bot detection must **not** be bypassed. Design a human
  handoff step (`rpa_pause_for_user("Complete MFA")`) instead.
- **Competition.** Power Automate Desktop (free on Windows 11), UiPath, and Python
  pywinauto/Playwright via reticulate. winrpa's niche is native R, no dependencies, and output
  as reviewable code.
- **CRAN friction.** Examples that launch browsers or processes, the Windows-only core, and
  compiled hooks. The unattended-run story isn't proven yet.

---

## Recommended roadmap (fix plan)

### Phase A: correctness fixes (small, do first) (done)

> **Status:** W1, W2, W3 and W6 are fixed and covered by tests. Navigation timestamps are now
> epoch ms, matching JS `Date.now()`. A caused navigation (within 3 s of the click or Enter)
> becomes `wait_navigation = TRUE`, and its redirect chain is not replayed. Secrets are named per
> site or window: `WINRPA_SECRET`, `WINRPA_SECRET_2`, … with a header comment listing each one.
> Host-less frames (`about:srcdoc`, `data:`) share their parent site's secret.
1. **W1: attribute navigations to the action that caused them.** In `rpa_web_record_emit`, a
   `navigate` within about 1500 ms of a click, Enter or submit is emitted as
   `rpa_web_wait_load(sess)` + `rpa_web_wait_network_idle(sess)` instead of `rpa_web_goto`.
   Only the first navigation, and typed-URL navigations (no preceding action), stay as `goto`.
2. **W2: two new exported helpers.** `rpa_web_select(target, value, css=)` and
   `rpa_web_press(target, key, css=)`. Both resolve the element with the existing
   `build_locate_js()`/`qDeep`, so deep selectors work. The key press goes through trusted
   `Input.dispatchKeyEvent` (keyDown/char/keyUp). Point the recorder emitter at them.
3. **W3: add `rpa_mouse_drag(x1, y1, x2, y2, button)`.** In C++, extend `input_dpi.cpp` with
   down → stepped moves → up, reusing the existing VirtualDesk normalisation. The emitter calls
   it.
4. **W6: one environment variable per secret field.** Name each from the selector or URL host,
   e.g. `WINRPA_SECRET_LOGIN_EXAMPLE_COM`, and list them all in a header comment of the
   generated script.

### Phase B: browser login and download (done)

> **Status:** done, and checked live in headless Edge on a local fixture page.
>
> - **Profiles and downloads:** `rpa_web_launch(profile =, downloads =, dialogs =)`. The everyday
>   Chrome/Edge "User Data" folders are refused, and a persistent profile is never deleted.
>   `rpa_web_download_dir()`, `rpa_web_wait_download()` and `rpa_web_downloads()` handle
>   downloads. The C++ reader thread tracks downloads and claims each one only once, then renames
>   it from its guid to the suggested name, made unique as `name (1).ext`.
> - **Cookies:** `rpa_web_cookies()` and `_save()`/`_load()`/`_clear()`, through
>   Storage.* with a fallback to Network.*. Loading keeps only CookieParam fields, keeps session
>   cookies as session cookies and skips expired ones.
> - **Dialogs:** answered on the reader thread, so the page never freezes. The default policy
>   `"auto"` accepts alert and beforeunload, and dismisses confirm and prompt. The other policies
>   are `"accept"` and `"dismiss"`. `rpa_web_on_dialog()` overrides the next dialog only, and
>   `rpa_web_dialogs()` holds the history. There is no R callback, because a synchronous R call
>   would block while a dialog is open.
> - **Tabs:** `rpa_web_tabs()`, `rpa_web_switch_tab(url=, title=, index=)` and
>   `rpa_web_close_tab()` work through DevTools `/json/list`. Each tab is a separate websocket
>   session rather than a flattened target. A popup session inherits the dialog policy and
>   download folder.
> - **Auto-wait:** `rpa_web_click()` waits until the element is visible, enabled, stable and
>   wins the hit test. `rpa_web_type()` waits until it is visible, enabled and not read-only.
>   Pass `force = TRUE` to skip these checks. When an element isn't ready in time, the error says
>   why, for example "covered by another element (div#overlay)".
> - **Pause for a person:** `rpa_pause_for_user()` shows a topmost OK/Cancel box, for MFA and
>   CAPTCHA.
> - `rpa_web_select()`, `rpa_web_press()` and `rpa_web_set_files()` auto-wait too (`wait = 10`),
>   so since Phase C the recorder no longer emits separate `rpa_web_wait_selector()` lines.

- `rpa_web_launch(profile = NULL, downloads = NULL, ...)`. `profile` is a persistent
  user-data-dir (dedicated, never the default one). `downloads` sends
  `Browser.setDownloadBehavior{behavior:"allowAndName", downloadPath, eventsEnabled:true}`.
- C++: track `Browser.downloadWillBegin`/`downloadProgress` in the event state, then add
  `rpa_web_wait_download(session, timeout)`, which returns the final path.
- `rpa_web_cookies_save(session, file)` / `rpa_web_cookies_load()` via
  `Network.getAllCookies`/`setCookies`. The file is plain JSON, so the docs must say to treat it
  as a secret.
- C++: handle `Page.javascriptDialogOpening` automatically (default policy dismiss, or a user
  callback). Expose `rpa_web_dialog(session, accept=, text=)`.
- Tabs: `rpa_web_tabs(session)` and `rpa_web_switch(session, url_pattern|index|"newest")`, using
  `Target.getTargets`/`attachToTarget` on the existing flattened-session code
  (`cdp_client.cpp:593`/`:678`).
- Auto-wait inside `rpa_web_click`/`rpa_web_type`. Before acting, poll until the element is
  visible, enabled, stable and receives the hit (`elementFromPoint` check). The generated script
  then drops its separate `wait_selector` lines.
- `rpa_pause_for_user(msg)` for the MFA/CAPTCHA handoff.

### Phase C: flow model, parameters and CSV loops (the core RPA value) (done)

> **Status:** done. Headless tests cover it, and a live run in headless Edge used a 3-row CSV.
>
> - **Flow model** (`R/flow.R`): `rpa_flow()` is a `winrpa_flow` data.frame with columns engine,
>   action, target (list), value, param, secret_key, wait, ts and opts. Both recorders now build a
>   flow (`$flow` on the recording) and emit through `rpa_flow_emit()`. The desktop script is
>   byte-for-byte the same as before: the existing recorder tests pass unchanged.
> - **Parameters:** `rpa_flow_suggest_params()` derives column names from `#id`, `name=`,
>   `data-testid` and the AutomationId, using the last ` >>> ` segment. `rpa_flow_parameterize()`
>   takes literals (`c(name = "Alice")`), step numbers, or the suggestion data.frame. Secret and
>   goto steps are never suggested.
> - **CSV loop:** `rpa_flow_emit(flow, data =, on_error =, retries =, loop =, secrets =)`.
>   - CSV columns are read as text.
>   - `loop =` picks the steps to repeat, so a login runs once before the loop.
>   - Each row is one `rpa_step()`.
>   - A CSV that already exists has its header checked against the parameters.
>   - Non-syntactic column names become `row[["first name"]]`.
> - **`rpa_step()` / `rpa_run_log()`** (`R/run.R`):
>   - Retries, then stops or skips.
>   - Logs label, status, attempts, timing and error.
>   - On failure it saves a web PNG and page HTML, or a desktop BMP and UIA tree, to
>     `getOption("winrpa.log_dir")`.
>   - The kill switch always stops, even under `skip`.
> - **Secrets** (`src/secrets.cpp`, `R/secrets.R`): `rpa_secret()` reads a Windows Credential
>   Manager generic credential (the kind `cmdkey /generic:` creates; UTF-16 or UTF-8 blobs) and
>   falls back to the environment variable. `rpa_secret_set()` / `rpa_secret_delete()` manage
>   credentials. `secrets = "credential"` emits `rpa_secret()`. `"env"` (`Sys.getenv`) stays the
>   default, so existing scripts keep working.
> - **Window titles:** with `data =` (or `generalize_titles = TRUE`), `"Book1 - Excel"` becomes
>   `title = " - Excel$", regex = TRUE` for about 30 well-known apps.
> - **Bug fixed along the way:** generated web scripts used a top-level
>   `on.exit(rpa_web_close(sess))`. Under `source()` that runs straight after its own line, which
>   closed the browser before the first step. Scripts now end with `rpa_web_close(sess)`. The
>   browser is also closed at R exit by the session finalizer. The same fix went into the README
>   snippet and nine web help-page examples.
> - **Known, not from this phase:** `R CMD check --as-cran` reports 0 errors and 0 warnings, plus
>   one NOTE about an empty `'NULL'` directory left in the check directory. The NOTE was already
>   there at the Phase B commit, and the examples alone don't reproduce it. Look into it in
>   Phase E.

- New `R/flow.R`. `rpa_flow()` is a step tibble-like data.frame with
  `engine` (desktop/web), `action`, `target` (list column of selector args), `value`,
  `secret_key`, `wait`, `ts`. The normalisers that exist today (`normalize_desktop_steps`, the
  web step loop) return flows. `rpa_record_emit`/`rpa_web_record_emit` become thin
  `rpa_flow_emit()` callers, so the existing tests keep passing.
- `rpa_flow_parameterize(flow, map)`, and `rpa_flow_suggest_params(flow)`, which lists the typed
  literals as candidate columns.
- `rpa_flow_emit(flow, data = NULL, on_error = c("stop","skip","retry"))`. With `data`, it emits
  ```r
  rows <- utils::read.csv("input.csv", stringsAsFactors = FALSE)
  for (i in seq_len(nrow(rows))) { row <- rows[i, ]
    rpa_step(i, { ...steps using row$col... }, on_error = "skip") }
  ```
- `rpa_step()` wrapper: logs timing to a run-log data.frame, takes a screenshot (desktop BMP or
  web PNG) and dumps the DOM/UIA tree on failure, and retries.
- Generalise window titles: drop document-specific prefixes (`"Book1 - Excel"` → regex
  `"- Excel$"`) when the window class or process is a known app.
- `rpa_secret(name)`: Windows Credential Manager read (`CredReadW`, new C++ in
  `input_dpi.cpp` or a new `secrets.cpp`), falling back to env var.

### Phase D: unify the engines (done, stretch items included)

> **Status:** the hybrid recorder, Electron launch and all three stretch items are done.
> Headless tests cover the merge (`tests/testthat/test-hybrid.R`). Two live checks passed:
> - a hybrid recording in headless Edge (login with a redacted password, typing, select);
> - Obsidian driven over CDP with a throwaway profile, and closed again.
>
> - **Hybrid recorder:** `rpa_record_start(web = sess)` starts the DOM recorder on `sess` as well.
>   - **Clock:** hook timestamps are `GetTickCount()` ms since boot, and the DOM recorder uses
>     epoch ms. One anchor is read at start (new `cpp_tick_count()` plus `Sys.time()`), and the
>     conversion handles the 49.7-day tick wrap.
>   - **Browser window:** desktop events in the browser's own process (`sess$pid`) are dropped in
>     favour of the DOM steps.
>   - **Merge:** `rpa_record_stop()` merges the two flows by time (`mode = "hybrid"`, raw DOM
>     events in `$web_events`). Pauses are recomputed across both engines, and secret keys are
>     renumbered so a desktop and a web password never share a variable.
>   - **Failure:** if the browser half cannot be collected, the desktop steps are returned with a
>     warning.
> - **Mixed-engine emission:** after browser steps, the emitter re-finds and re-focuses the last
>   desktop window before the next desktop step. The element lookup then waits again. This works
>   for hand-written flows too.
> - **`rpa_electron_launch(exe, args, url, port, timeout, profile, dialogs)`:**
>   - `cpp_cdp_launch()` gained an `electron` flag: no `--headless`, `--no-first-run`, background
>     or sync switches, and no temp profile (the app keeps its own unless `profile =` is given).
>   - No `about:blank` argument is passed, and no blank page is opened in the app; it attaches to
>     the app's first window.
>   - The session has `browser = "electron"`. Recording it emits `sess <- rpa_electron_launch(...)`
>     and skips the `goto` to the app's own bundle.
> - **Limitations:**
>   - Injected input is ignored by the desktop hooks, so the desktop half of a hybrid recording can
>     only be checked with real hands; it is covered headlessly with mock events.
>   - An Electron app that is already running usually hands the launch to the existing instance.
>   - Some apps refuse or strip the debugging switch.
> - **Image-template fallback** (`src/image_match.cpp`, `R/image.R`):
>   - `rpa_find_image()`, `rpa_wait_image()` and `rpa_click_image()` find a template on the live
>     screen (or in a `region`, an element or a saved image) by grayscale normalised
>     cross-correlation. There is no OpenCV: BMP is decoded natively, PNG/JPEG through WIC.
>   - **Speed:** a blurred coarse pass on a half-step grid, then a full-resolution refine around
>     each peak. A full-screen search takes about 0.2-0.3 s live; all four live templates were found
>     at their exact position with score 1.0.
>   - **Recording:** `rpa_record_start(image_dir =)` saves an 80 x 40 patch around each click.
>     A click UI Automation cannot name (Citrix, canvas) becomes an `image_click` flow step, which
>     emits `rpa_click_image("click_0001.bmp", offset = ...)` instead of fixed coordinates. Unused
>     patches are deleted on stop.
>   - `rpa_screenshot(region = c(x, y, w, h))` captures part of the screen.
> - **`rpa_schedule()`** (`R/schedule.R`):
>   - Registers a Task Scheduler task from XML (locale-independent dates) in the `\winrpa\`
>     folder: once, every n minutes/hours/days/weeks, monthly days, or at log-on.
>   - The task runs `Rscript` as you, only while you are logged on (desktop steps need an unlocked
>     desktop). It starts when available after a missed time, never runs twice at once, has a time
>     limit, and appends output to a `.log` next to the script.
>   - `rpa_schedule_list()`, `rpa_schedule_run()` and `rpa_schedule_remove()` cover the rest, and
>     `dry_run = TRUE` returns the XML and the `schtasks` command.
>   - Tested headlessly from the generated XML, and live once:
>     - a daily task was registered, listed and run on demand;
>     - it wrote its output and log, with last result 0;
>     - it was then removed.
>   - The live run found a quoting bug: the folder argument `"\winrpa\"` lost its closing quote. It is
>     fixed, with a test.
> - **RStudio addins** (`R/addin.R`, `inst/rstudio/addins.dcf`):
>   - **Record actions (panel)** is a miniUI gadget with Start/Stop (and the hotkey), a live event
>     count, an optional image folder, and an optional CSV loop with tick-boxes for typed values.
>     *Insert* puts the code at the cursor.
>   - **Start recording** and **Stop recording and insert code** do the same without the panel and
>     can be bound to shortcuts.
>   - shiny, miniUI and rstudioapi are Suggests only. The panel server is tested with
>     `shiny::testServer()` and a fake recorder.
>   - Checked by hand in RStudio (R 4.5.1):
>     - all three add-ins show under WINRPA in the Addins menu;
>     - the panel opens in the Viewer, and Start, Stop, the image and CSV options, and Insert work;
>     - Start recording and Stop recording and insert code also work.
>
>     This found a bug: with nothing recorded and the CSV loop ticked, `rpa_flow_emit()` failed
>     in `seq_len()`. It is fixed, with a test.
>
> - **Real-site check (data.gov.sg, hawker centre closure CSV).** Recording the search, result and
>   *Download CSV* and replaying the generated script found two recorder gaps, now fixed:
>   - React Aria and similar framework ids (`react-aria…_r_96_`) change on every load. The
>     recorder now skips them and falls back to `placeholder`, then to a text XPath such as
>     `//button[starts-with(normalize-space(.), "Download CSV")]` (a trailing "(77.7 KB)" is
>     dropped).
>   - Downloads were not recorded, so the script closed the browser too early. A download is now
>     a flow step: the script sets `rpa_web_download_dir(sess, "downloads")` and calls
>     `rpa_web_wait_download()` after the click.
>
>   - `rpa_web_wait_network_idle()` timed out on the site: it was quiet for 6 s, but three
>     requests never closed. It now treats the page as idle after `stall_ms` (default 3000) with
>     no network activity, even if requests are still open (`stall_ms = Inf` restores the old
>     rule). A live test holds a request open against a local socket that never answers.
>
>   The replay downloaded the same file byte for byte.

- Hybrid recorder: `rpa_record_start(web = sess)` also starts the DOM recorder on `sess`. When
  merging, desktop events whose `win_pid` equals `sess$pid` are dropped in favour of DOM events,
  and the result is time-ordered into one flow.
- `rpa_electron_launch(exe, args)`: reuse `cpp_cdp_launch` with a `mode = "electron"` flag that
  skips `--headless`, `--no-first-run` and the temp profile.
- Then the stretch items: image-template fallback, `rpa_schedule()`, RStudio addin recorder
  panel (all done).

### Phase E: engineering hygiene (done)

> **Status:**
> - **CI** (`.github/workflows/R-CMD-check.yaml`): `R CMD check --as-cran` on windows-latest and
>   ubuntu-latest (the non-Windows stub build). Warnings fail the run. `NOT_CRAN=true`, so on
>   Windows the live browser tests run against the runner's preinstalled Edge. The desktop tests
>   still skip because the runner has no interactive desktop. README has the status badge.
> - **Live browser tests** (`tests/testthat/test-live-browser.R`, fixture pages in
>   `tests/testthat/fixtures/site/`). Five tests, 19 expectations, all passing locally in headless
>   Edge:
>   - typing, a normal `<select>` and a shadow-DOM (` >>> `) select, then Enter submits the form;
>   - a recorded link click is emitted as one click, with no extra `goto`;
>   - a download lands in the download folder with the right name and content;
>   - `confirm()` is accepted and then dismissed as the dialog policy changes, and both are logged;
>   - a `target=_blank` link opens a tab that `rpa_web_switch_tab()` can reach.
>
>   They are skipped on CRAN, off Windows, when no browser can be launched, or when
>   `WINRPA_SKIP_BROWSER=true`.
> - **The `'NULL'` note:**
>   - A one-function test package checked on the same machine gets the same `'NULL'` folders, so
>     the folder comes from the local R toolchain, not from winrpa.
>   - The note is documented in `cran-comments.md`. The other note ("unable to verify current
>     time") only appears offline.

- `.github/workflows/R-CMD-check.yaml` (windows-latest plus ubuntu stub build).
- Live-browser tests guarded by `skip_on_cran()` against a local `file://` or `data:` fixture
  page, covering link navigation, select, Enter, download and dialog.

---

## Critical files
- `R/recorder_web.R`: W1/W2 emitter fixes, then migrate to the flow model
- `R/recorder.R`: W3/W5/W6, then migrate to the flow model
- `R/web.R`: `rpa_web_select`, `rpa_web_press`, auto-wait, cookies, tabs, downloads
- `src/cdp_client.cpp`: download, dialog and target events; profile/download launch flags
- `src/input_dpi.cpp`: `cpp_mouse_drag`; `src/cpp11.cpp` + `R/cpp11.R` regenerated via `cpp11::cpp_register()`
- new `R/flow.R`, new `tests/testthat/test-flow.R`

Reuse: `build_locate_js()`/`build_query_deep_js()` (`R/web.R:98-130`), `cdp_call`/`cdp_eval_raw`,
`rpa_wait_for` + `dump_debug_artifacts` (`R/waits.R`), `format_named_call_args`/`r_quote_str`
(`R/recorder.R`), the flattened child-session plumbing in `cdp_client.cpp:593-700`.

## Verification
- Headless: `devtools::test()`. New emitter tests feed synthetic events (click → navigate within
  300 ms must emit `wait_load`, not `goto`; a deep-selector `select` must emit `rpa_web_select`;
  a drag must emit `rpa_mouse_drag`; two password fields must emit two different secret keys).
  Flow tests check that the parameterise → emit-with-CSV round-trip parses (`parse(text=)`) and
  that the loop body references `row$...`.
- Live (Windows, interactive): use a local fixture HTML with a login form, `<select>`, a
  `target=_blank` link, an `alert()` and a download link. Record it, emit with a 3-row CSV, run,
  and assert three downloaded files plus no duplicate navigations in the run log. Re-run the
  Notepad quick start for desktop regressions.
- `R CMD check --as-cran`: clean on Windows. The non-Windows stub build compiles.
