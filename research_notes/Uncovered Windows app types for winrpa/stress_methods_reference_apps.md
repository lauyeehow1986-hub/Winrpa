# Stress-testing a Windows UI-automation library: reference test apps, chaos conditions, metrics, vendor limitations

Scope: winrpa (R; UIA + SendInput + PostMessage + CDP). It already stress-tests a synthetic "CardioSys" app in six frameworks with a chaos knob. Researched 11-12 Dec 2026. The session hit a tool rate limit and was cut short. Claims marked **[unverified this session]** come from prior knowledge, not from a page fetched here. Treat them as leads to check, not as facts.

## 1. Reusable open-source test applications and fixtures

### Takeaway
Three projects ship reusable target apps you can point winrpa at: FlaUI (a WinForms app and a WPF app, MIT), pywinauto (MFC, WinForms, WPF, Qt and GTK samples plus ControlSpy, BSD-3) and Playwright's WebView2 fixture (a pattern for CDP-over-WebView2). WinAppDriver's samples only drive inbox apps (Calculator, Alarms & Clock, Notepad), and those apps change between Windows releases. They are poor as fixed fixtures. Re-using FlaUI's and pywinauto's apps would add framework and control coverage that CardioSys lacks: MFC, common-controls breadth, Qt and GTK. It would not replace CardioSys's workflow and chaos design.

### Cited Findings
- **FlaUI** (`src/TestApplications/`) contains two projects, `WinFormsApplication` and `WpfApplication` — [FlaUI TestApplications](https://github.com/FlaUI/FlaUI/tree/master/src/TestApplications)
- FlaUI is MIT-licensed. It supports Win32, WinForms, WPF and Store Apps. Its own UI tests live in `src/FlaUI.Core.UITests`. It builds from source with `build.ps1`/`build.cake` or installs from NuGet. The fetched page gave no last-commit or release date, so maintenance status is unconfirmed — [FlaUI README](https://github.com/FlaUI/FlaUI)
- FlaUI's README states that UIA2 (managed) "works poorly with WPF and Store Apps", and that UIA3 (COM) works well with WPF and Store Apps "but can have bugs with WinForms". This is a documented framework-dependent difference to test winrpa against. — [FlaUI README](https://github.com/FlaUI/FlaUI)
- The FlaUI README's Calculator example only works on the pre-Windows-8 legacy calculator. This shows why inbox apps are brittle fixtures. — [FlaUI README](https://github.com/FlaUI/FlaUI)
- **pywinauto `apps/`** holds `ControlSpy_20`, `controlspy0998`, `Gtk_samples`, `MFC_samples`, `MFC_tutorial`, `MouseTester`, `Notepad2-mod`, `Qt_Python_samples`, `WPF_samples` and `WinForms_samples`. Its readme says the folder "contains test applications (mostly binaries) which are used for unit testing." — [pywinauto apps (atspi branch)](https://github.com/pywinauto/pywinauto/tree/atspi/apps)
- pywinauto has been BSD 3-clause since 0.6.0 (earlier versions were LGPL) — [pywinauto GitHub mirror](https://github.com/airelil/pywinauto); [libraries.io](https://libraries.io/pypi/pywinauto)
- **WinAppDriver** samples (C# and Java) target Alarms & Clock (UWP, launched by package ID; scroll to '55' and select), Calculator (UWP, find by name) and Notepad (Win32, launched by exe path). The WinAppDriver server itself is not open source, but its samples and tests are. — [microsoft/WinAppDriver](https://github.com/Microsoft/WinAppDriver); [WinAppDriver FAQ](https://github.com/Microsoft/WinAppDriver/wiki/Frequently-Asked-Questions); [Authoring Your Own Test Script](https://github.com/microsoft/WinAppDriver/wiki/Authoring-Your-Own-Test-Script)
- Appium's Windows driver wraps WinAppDriver — [appium-windows-driver](https://github.com/appium/appium-windows-driver)
- **Playwright WebView2 fixture**:
  - Enable CDP with `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=<port>`, or `CoreWebView2EnvironmentOptions`. Connect with `connectOverCDP`.
  - Give each worker its own port and `WEBVIEW2_USER_DATA_FOLDER`, because all instances share a default user data folder.
  - The fixture launches a sample `webview2.exe` (net8.0-windows) and waits for a "WebView2 initialized" line on stdout before connecting. Teardown uses `taskkill` and deletes the folder.
  - Caveat: `contexts()[0]`/`pages()[0]` assumes the first context and page are the right ones.
  - [Playwright WebView2 docs](https://playwright.dev/docs/webview2)
- Microsoft's UIA provider samples are natural seeds for a slow-provider or huge-tree fixture:
  - Managed *Fragment Provider* sample: a custom list box in a WinForms window. The list box is the fragment root and its items are fragment elements; the tree shape comes from `IRawElementProviderFragment::Navigate`.
  - Native *FragmentProviderUnmanaged* (C++): installed with the Windows SDK.
  - *Simple Provider* sample.
  - One Microsoft blog notes the original sample projects "were lost at some point", so check the current windows-classic-samples repo for the code.
  - [MS Learn UIA samples](https://learn.microsoft.com/en-us/windows/win32/winauto/samples-entry); [Fragment Provider Sample](https://msdn.microsoft.com/en-us/library/ms771502); [FragmentProviderUnmanaged](https://msdn.microsoft.com/en-us/library/dd894048(v=vs.85)); [Server-side provider guide](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-serversideprovider); [Custom providers in depth pt 5](https://learn.microsoft.com/en-us/archive/blogs/winuiautomation/custom-ui-automation-providers-in-depth-part-5)
- Microsoft publishes per-monitor DPI samples that double as DPI test targets: Win32 `DPIAwarenessPerWindow` in Windows-classic-samples and WPF `PerMonitorDPI` in WPF-Samples — [MS Learn High DPI](https://learn.microsoft.com/en-us/windows/win32/hidpi/high-dpi-desktop-application-development-on-windows)

### Inferences
- Lowest-effort addition: a "foreign fixtures" tier that runs winrpa's generic primitives against the FlaUI WinForms/WPF apps (MIT, buildable with the .NET SDK) and pywinauto's prebuilt MFC/Qt binaries.
  - Generic primitives here means find by name or AutomationId, Invoke, Toggle, Select, ExpandCollapse, ValueSet and tree walk.
  - pywinauto's binaries cover MFC and Qt, which CardioSys doesn't. Their provenance is unknown, so use them only on a test machine, consistent with the "no untrusted executables" rule. Building the MFC samples from source would need Visual Studio's MFC workload.
- Playwright's WebView2 fixture maps directly onto winrpa's CDP path and its WebView2-pid bug.
  - Copy the pattern: per-run port and user data folder, a stdout readiness handshake, and a teardown that kills the whole process tree.
  - The "first context/page" caveat is the CDP analogue of the cross-process pid problem. Pick the target by URL or title, not by index.
- Inbox apps (Calculator, Notepad, Alarms) are moving targets. Notepad on Windows 11 is a packaged WinUI app, not classic Win32 **[unverified this session]**. Use them as smoke tests only, not as pinned fixtures.
- Other candidates not checked this session (all **[unverified this session]**):
  - Accessibility Insights for Windows's test targets
  - Windows-classic-samples' UIAutomation provider and client samples (C++, MIT): fragment and simple providers, useful for building a deliberately slow or huge custom provider
  - WinUI 3 Gallery and WPF Gallery: rich control galleries, MIT
  - AutoIt's and AutoHotkey's GUI demo scripts

### Gaps
- Not checked: the contents of FlaUI's test apps (which controls and dialogs they include), pywinauto's sample licences, and the binaries' provenance.
- Not checked: Accessibility Insights test targets, AutoIt and AutoHotkey test GUIs, and the Windows-classic-samples UIA samples. The rate limit cut the session short.
- No independent reference app was found that bundles chaos (random dialogs, splash delays) the way CardioSys does. This suggests CardioSys's design has no ready-made substitute, but a negative search is weak evidence.

## 2. Environmental conditions that break automation, and how to inject them

### Takeaway
Display scaling and DPI mismatch, a locked or disconnected desktop, UIPI/elevation mismatch, virtualization of large lists, and custom-rendered UI are the best-documented breakers. Most can be injected per process without changing system settings.
- DPI: per-thread or per-process DPI awareness, plus a per-monitor-DPI sample app.
- Slowness: job-object CPU hard caps.
- Large trees: synthetic big grids in CardioSys.

System-wide changes need the user's approval: scale factor, display language, high contrast, screen lock and animation settings. Elevated test apps (for UIPI) need admin rights.

### Cited Findings
**DPI and scaling**
- Windows has four DPI awareness modes: Unaware, System, Per-Monitor and Per-Monitor V2 (PMv2).
  - Unaware and System apps are bitmap-stretched when DPI changes.
  - Per-Monitor apps receive WM_DPICHANGED instead.
  - WinForms has only "limited" automatic per-monitor scaling. GDI, GDI+ and MFC have none.
  - [MS Learn High DPI](https://learn.microsoft.com/en-us/windows/win32/hidpi/high-dpi-desktop-application-development-on-windows)
- Coordinate virtualization: for a DPI-unaware thread, Windows "will virtualize the answer… as if the screen were in 96 DPI units". Microsoft admits which APIs return virtualized values "is not currently sufficiently documented". Since Windows 10 1607, DPI awareness can be set per top-level window via `SetThreadDpiAwarenessContext`. — [MS Learn High DPI](https://learn.microsoft.com/en-us/windows/win32/hidpi/high-dpi-desktop-application-development-on-windows)
- Microsoft's own DPI test matrix:
  1. Move windows between displays of different DPI.
  2. Start on displays of different DPI.
  3. Change the scale factor while the app runs.
  4. Change the primary display, sign out, then sign back in.
  - [MS Learn High DPI](https://learn.microsoft.com/en-us/windows/win32/hidpi/high-dpi-desktop-application-development-on-windows)
- "The UI Automation API does not use logical coordinates", so a UIA client in a non-96-DPI environment can get wrong results by default — [MS Learn: UI Automation and screen scaling](https://learn.microsoft.com/en-ca/%20dotnet/framework/ui-automation/ui-automation-and-screen-scaling); [Understanding Screen Scaling Issues](https://learn.microsoft.com/cs-cz/windows/win32/winauto/uiauto-screenscaling)
- A DPI change can trigger a forced reset of process DPI awareness when parent and child HWNDs differ in awareness, for example cross-process CreateWindow or SetParent. This affects embedded and reparented windows such as WebView2 or plug-in hosts. — [MS Learn High DPI](https://learn.microsoft.com/en-us/windows/win32/hidpi/high-dpi-desktop-application-development-on-windows)

**Slow machine**
- Job objects support a CPU hard cap via `JOBOBJECT_CPU_RATE_CONTROL_INFORMATION`.
  - Set `ENABLE|HARD_CAP` with `CpuRate` = percent x 100 (2000 = 20%). Once the cap is hit, the job's threads don't run until the next interval.
  - `MIN_MAX_RATE` and `WEIGHT_BASED` (weights 1-9) are alternatives.
  - Available since Windows 8. It is unavailable under Remote Desktop Services when Dynamic Fair Share Scheduling is active.
  - [MS Learn JOBOBJECT_CPU_RATE_CONTROL_INFORMATION](https://learn.microsoft.com/en-us/windows/win32/api/winnt/ns-winnt-jobobject_cpu_rate_control_information)

**Large trees and virtualization**
- Virtualized items are not in the UIA tree.
  - The pattern is: search the subtree; if not found, use `ItemContainerPattern.FindItemByProperty`, then `VirtualizedItemPattern.Realize`, then `ScrollItemPattern.ScrollIntoView`. Don't rely on Realize to scroll.
  - `UIA_E_ELEMENTNOTAVAILABLE` signals a possibly virtualized item.
  - Realize placeholders immediately. They go stale if the viewport changes or FindItemByProperty is called again.
  - [MS Learn: Working with virtualized items](https://learn.microsoft.com/pl-pl/windows/win32/winauto/uiauto-workingwithvirtualizeditems); [How to retrieve a virtualized item](https://learn.microsoft.com/en-ca/Windows/Win32/winauto/uiauto-howto-retrieve-virtualized-item)
- Without caching, a UIA client makes one cross-process call per property.
  - `CacheRequest` batches the calls, but only elements retrieved while the request is active are cached.
  - Caching a pattern doesn't cache its properties; add each one explicitly.
  - The gain is largest for WPF and custom server-side providers.
  - [MS Learn: Caching in UIA clients](https://learn.microsoft.com/en-us/windows/desktop/WinAuto/uiauto-cachingforclients); [Caching in UI Automation Clients (.NET)](https://learn.microsoft.com/nb-no/dotnet/framework/ui-automation/caching-in-ui-automation-clients)

**Lock screen, RDP, UIPI, focus**
- Power Automate (PAD):
  - A locked desktop blocks UI automation.
  - A UAC prompt at session start can block it.
  - UIPI blocks automation when the app and the robot run with different rights; run both with the same rights.
  - Some apps crash under the UIA3 focus-changed listener; the workaround is the `UIA3.DisableFocusEvent` setting.
  - [PAD UIPI issues](https://learn.microsoft.com/en-us/troubleshoot/power-platform/power-automate/desktop-flows/ui-automation/uipi-issues); [PAD app crashes](https://learn.microsoft.com/en-au/troubleshoot/power-platform/power-automate/desktop-flows/desktop-application-crashes-ui-automation); [PAD cannot interact](https://learn.microsoft.com/en-us/troubleshoot/power-platform/power-automate/cannot-interact-with-desktop-application)
- RDP: keystrokes fail when the RDP window is minimized or disconnected (Automation Anywhere community) — [AA forum](https://community.automationanywhere.com/developers-forum-36/keystrokes-not-working-when-rdp-window-is-minimized-or-disconnected-14379)
- PAD's runtime clicks fail on RDP — [PAD no clicks on runtime (RDP)](https://learn.microsoft.com/en-us/troubleshoot/power-platform/power-automate/desktop-flows/ui-automation/ui-rdp-automation/no-clicks-on-runtime)

### Inferences (injection recipes; Windows 11 Home; approval flags)
Per-process, no admin needed, reversible:
- **DPI**:
  - Run winrpa's client thread in each awareness context via `SetThreadDpiAwarenessContext`. Run the target app with a manifest or compatibility override for Unaware, System and PMv2. This tests coordinate conversion without touching the system.
  - The per-user compatibility layer `HKCU\...\AppCompatFlags\Layers` with `HIGHDPIAWARE`/`DPIUNAWARE`/`GDIDPISCALING` is **[unverified this session]**.
  - Changing the actual scale factor (100/125/150/200%) or rotation changes system settings and **needs approval**. The per-monitor registry key `HKCU\Control Panel\Desktop\PerMonitorSettings` and the `ChangeDisplaySettingsEx` rotation API are **[unverified this session]**.
  - Mixed-DPI multi-monitor needs a second physical or indirect display. A virtual display driver needs admin and an install, so it is excluded here.
- **Slow machine**: put the target in a job object with a hard cap (e.g. 10%, 25%, 50%). The tester's own process can create the job and assign a child it launched, without admin **[assignment rules unverified this session]**. This is more reproducible than changing power plans, which is a system setting and **needs approval**. Add timer-driven UI-thread stalls inside CardioSys to simulate "Not Responding". Use stalls both shorter and longer than 5 s: Windows treats an app as not responding when it hasn't called PeekMessage "within the internal timeout period of 5 seconds", and this timeout is "subject to change". `IsHungAppWindow` returns TRUE for ghost windows, so winrpa could use it as a hang detector, but it is marked "not intended for general use". — [MS Learn IsHungAppWindow](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-ishungappwindow)
- **Memory pressure**: a job-object memory limit on the target (`JOBOBJECT_EXTENDED_LIMIT_INFORMATION`) or a balloon process **[unverified this session]**.
- **Large and deep trees**: add CardioSys modes with a 10k-row grid (virtualized and non-virtualized), a 20-level tree, and a custom UIA provider that sleeps N ms per call. Measure time-to-find with and without CacheRequest and with ItemContainer+Realize.
- **Focus stealing and toasts**: CardioSys's chaos can spawn a separate process that calls `SetForegroundWindow` or shows topmost windows. Real toasts can be raised from a packaged or AUMID-registered sender **[unverified this session]**.
- **Crash and restart**: kill the target mid-step (`TerminateProcess`). Application Verifier can inject low-resource faults, but it is a Windows SDK install with admin, so it is excluded unless the user approves **[unverified this session]**.

System-wide, **needs user approval** (and an exact revert script):
- High contrast (`SystemParametersInfo SPI_SETHIGHCONTRAST`)
- Dark mode (`HKCU\...\Themes\Personalize\AppsUseLightTheme`)
- Animations off (`SPI_SETCLIENTAREAANIMATION`)
- Text scaling (`HKCU\Software\Microsoft\Accessibility\TextScaleFactor`)
- Display language, RTL, keyboard layouts and IME (`Set-WinUserLanguageList`; language packs need a download and admin)
- Screen lock (`LockWorkStation`, reversible only by the user signing in)
- RDP disconnect (Windows 11 Home cannot host RDP sessions, so this needs a Pro machine)
- Defender behaviour

All registry and SPI names here are **[unverified this session]**. A cheaper RTL test: build an RTL variant of CardioSys (`WS_EX_LAYOUTRTL`, WPF `FlowDirection=RightToLeft`, Electron `dir=rtl`) plus localized strings, which needs no OS change.

### Gaps
- Not verified: the Windows 11 Home availability of language-pack install, high-contrast and text-scale APIs.
- Not checked: whether `SetThreadDpiAwarenessContext` changes the coordinates winrpa's UIA calls return (UIA3 is documented as physical-pixel based).
- Not researched: antivirus sandboxing effects (Defender ASR, Smart App Control blocking unsigned test apps).

## 3. Metrics and pass criteria

### Takeaway
No published, standard RPA robustness benchmark was found. The usable precedents are three:
- Agent benchmarks: Windows Agent Arena reports task success rate against a human baseline.
- Flaky-test research: a root-cause taxonomy in which async waits dominate.
- Vendor operational KPIs: not found this session.

For winrpa, the defensible metrics are:
- Per-step and per-run pass rate per framework x condition.
- Flake rate: a run that both passes and fails across N identical seeded reruns.
- Recovery rate: the share of injected interruptions handled without aborting.
- p50/p95 time per step.
- Fault-detection yield: bugs found per 1,000 runs.

### Cited Findings
- **Windows Agent Arena** (Bonatti et al., 2024; NeurIPS 2024 workshop/track):
  - 154 tasks, about two thirds adapted from OSWorld (369 tasks) and a third Windows-native.
  - The best agent (Set-of-Marks plus the UIA accessibility tree) reached 19.5% success against 74.5% for unassisted humans.
  - Human success ranged from 91.7% on Windows Utilities tasks to 42.8% on VLC tasks.
  - Success is judged by per-task evaluation scripts checking final state.
  - [arXiv 2409.08264](https://arxiv.org/abs/2409.08264); [Microsoft Research](https://www.microsoft.com/en-us/research/publication/windows-agent-arena-evaluating-multi-modal-os-agents-at-scale/)
- **UI-based flaky tests** (Romano et al., ICSE 2021):
  - 235 flaky UI tests from 62 projects (25 web, 37 Android).
  - Root-cause groups: Async Wait, Environment, Test Runner API Issues, Test Script Logic.
  - Async Wait accounts for 52.0% on web vs 32.5% on mobile. Platform issues: 21.7% mobile vs 10.5% web. Layout differences: 5.3% web vs 1.2% mobile.
  - [arXiv 2103.02669](https://arxiv.org/abs/2103.02669); [ICSE 2021](https://2021.icse-conferences.org/details/icse-2021-papers/54/An-Empirical-Analysis-of-UI-based-Flaky-Tests)
- An Android flakiness study (Thorve, Sreshtha, Meng) found 77 flakiness-related commits in 29 Android projects, with five root causes including Dependency, Program Logic and UI — [VT PDF](https://people.cs.vt.edu/nm8247/publications/empirical-study-flaky-pdf.pdf)

### Inferences
- winrpa's chaos design (event log plus PDF-validity oracle) already matches Windows Agent Arena's "final-state evaluator" approach. That is a stronger oracle than "no exception thrown".
- Report results as a framework x condition matrix with Wilson confidence intervals. With 100 runs and 0 failures, the upper 95% bound on failure rate is about 3.7% (rule of three: 3/n = 3%). This makes the "how many runs is enough" question explicit.
- Romano et al.'s taxonomy maps onto winrpa's bugs:
  - Async Wait: modal-blocking pattern calls; splash delays.
  - Environment: the firewall dimming layer; DPI.
  - Test Runner API: ListView Invoke semantics; the owned-window root gap.
  - Classifying each new bug this way would make the suite's coverage auditable.
- Suggested pass criteria (a proposal, not a published standard):
  - At least 99% per-step success at chaos 0. At least 95% run success at chaos 0.4, with 100% of failures producing a complete diagnostic dump.
  - 0 silent wrong-outcome runs (the event log disagrees with the script's belief). Count these separately from loud failures, because they are the dangerous class in clinical use.

### Gaps
- Not found: published RPA-specific robustness benchmarks or vendor KPIs (e.g. UiPath "bot success rate" or exception-rate definitions). Searches were cut short.
- Not checked: newer Windows Agent Arena or OSWorld results (2025-26) and OSWorld-Verified.
- No academic paper specific to Windows desktop UIA flakiness was found.

## 4. Conditions vendors document as known limitations

### Takeaway
All four vendors document resolution and DPI mismatch between design and runtime as a top cause of failure. Microsoft (Power Automate) also documents locked desktops, UAC prompts, UIPI elevation mismatch, custom-rendered UIs and focus-event crashes. UiPath documents DPI offsets in Citrix, RDP and multi-monitor setups. Locked screens appear in vendor community forums rather than formal docs.

### Cited Findings
- **UiPath**:
  - Citrix Workspace App 2206+ without a High-DPI policy: element selection may fail above 100% scaling. Citrix sessions must be restarted after DPI changes. With mixed DPI across monitors, moving a window between them offsets selection.
  - RDP: selection is offset after a remote scaling change until the session reconnects. Smart-Scaling `.rdp` files cause offsets, so use Default.rdp.
  - Legacy workflows need the ScaleCoordinates tool, and "not all applications properly respond to scaling".
  - [UiPath Citrix known issues](https://docs.uipath.com/studio/standalone/2023.4/user-guide/known-issues-and-limitations-citrix); [UiPath RDP known issues](https://docs.uipath.com/studio/v2020.10/docs/rdp-known-issues-and-limitations); [UiPath best practices and limitations](https://docs.uipath.com/studio/v2020.10/docs/best-practices-and-limitations); [ScaleCoordinates tool](https://docs.uipath.com/studio/v2020.10/docs/the-scalecoordinates-migration-tool)
- **Power Automate Desktop**:
  - Screen configuration (resolution, DPI, scaling) "must remain static at runtime and match" development. Unattended runs may use a lower resolution, which hides elements; a registry setting can force the resolution.
  - Setting scaling to 100% is suggested. SAP clicks fail at non-100% DPI.
  - Custom-rendered UIs are incompatible with accessibility APIs.
  - [PAD element picker can't see elements](https://learn.microsoft.com/en-us/troubleshoot/power-platform/power-automate/desktop-flows/ui-automation/element-picker-cant-see-elements); [PAD set screen resolution unattended](https://learn.microsoft.com/en-us/power-automate/desktop-flows/how-to/set-screen-resolution-unattended-mode); [PAD SAP click DPI](https://learn.microsoft.com/en-us/troubleshoot/power-platform/power-automate/desktop-flows/ui-automation/ui-sap-automation/sap-click-element-dpi); [PAD UI automation action fails](https://learn.microsoft.com/en-us/troubleshoot/power-platform/power-automate/ui-automation-action-fails-errors)
  - PAD's locked-desktop, UAC, UIPI and focus-event-crash items are cited under Section 2.
- **Automation Anywhere**: "any change in screen resolution, scaling, or zooming might cause change in the coordinates". Keep the Bot Creator and Bot Runner settings matched. SAP Logon is reliable only at 100% DPI. — [AA resolution-dependent packages](https://docs.automationanywhere.com/bundle/enterprise-v2019/page/enterprise-cloud/topics/control-room/administration/settings/resolution-dependent-packages.html)
  - AA community: resolution resets after a workspace reboot; keystrokes fail when the RDP window is minimized or disconnected — [AA forum: resolution reset](https://community.automationanywhere.com/developers-forum-36/screen-resolution-reset-after-workspaces-reboot-91251); [AA forum: RDP minimized](https://community.automationanywhere.com/developers-forum-36/keystrokes-not-working-when-rdp-window-is-minimized-or-disconnected-14379)
- **Blue Prism** (community, not formal docs):
  - A Blue Prism staff member says the lock screen must be disabled on VMs.
  - Scaling displaces elements as Blue Prism sees them, and 175% scaling "only works partly".
  - Processes fail on VMs with smaller resolutions.
  - [BP lock screen](https://community.blueprism.com/t5/Getting-Started/Lock-screen/m-p/38299/highlight/true); [BP scaling 175%](https://community.blueprism.com/t5/Product-Forum/Display-settings-Scaling-175-only-works-partly/m-p/122310); [BP unattended resolution](https://community.blueprism.com/t5/Product-Forum/Change-screen-resolution-on-VM-that-run-unattended-processes/m-p/90485)
- IBM RPA errors with "application is not supported on custom DPI scaling configurations" — [IBM community](https://community.ibm.com/community/user/discussion/error-this-application-is-not-supported-on-custom-dpiscaling-configurations)

### Inferences
- The vendor consensus amounts to "freeze the environment" (same resolution, 100% DPI, no lock, same integrity level). For winrpa, the market-relevant robustness claim is to survive what vendors tell users to avoid: DPI mismatch, a window moved across monitors, an elevated target, and lock or disconnect with a clear diagnostic.
- Vendors mostly treat locked-screen and RDP-minimized states as hard limits. winrpa can't beat these either with SendInput (input needs an active, unlocked desktop). It should detect the state and fail fast with a precise message. Its PostMessage and UIA pattern paths may still work in some of these states. This is worth testing; it is **[unverified this session]**.

### Gaps
- Not found: formal Blue Prism and Automation Anywhere docs on lock screens, high contrast, non-English UI, IME or dark mode. UiPath's current (2025-26) docs were not checked; the cited pages are 2019-2023 versions.
- No vendor documentation was found on large-tree or UIA provider slowness limits.
