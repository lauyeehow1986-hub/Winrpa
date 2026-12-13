# Stress winrpa where UI Automation goes blind

The six CardioSys builds that pass today (Electron, raw Win32, Lazarus LCL, Delphi VCL, WPF on .NET 10, and a WinForms host with WebView2) all test one access path: **a UIA tree that is present and complete, or a CDP port that is already open**. There are roughly thirty Windows application forms that winrpa has never been stress-tested against. They fall into four access paths the suite has not exercised:

- **Partial or lazy UIA**: Flutter, QML, the WinForms DataGridView on .NET Framework, virtualized WPF grids, WinUI 3 popups, and GTK 4.
- **A non-UIA semantic channel**: the Java Access Bridge for Swing, CDP that must be injected for Tauri, Wails, Neutralino and CefSharp, MSHTML COM, and the s3270 screen buffer.
- **Pixels only**: RDP, Citrix, VNC, Dear ImGui, Kivy, CustomTkinter, and Swing with the Access Bridge off.
- **Privilege and process boundaries**: elevated targets behind UIPI, ApplicationFrameHost-hosted UWP, and packaged apps launched by AUMID.

Today's installs make the cheapest half of the gaps buildable without further approval: Rust/Tauri, Go, PySide6 with Qt WebEngine, wxPython, Dear PyGui, Textual and CustomTkinter. So do the tools already on the machine: JDK 25 with `jabswitch` and `windowsaccessbridge-64.dll`, the .NET Framework 4.8 targeting pack, AxImp, mshta, Excel and Flutter. That covers **13 prototypes in Tier 1**. A second group of 12 needs only a NuGet restore (pre-approved) or a small fetch or install. The remote-delivery and green-screen cases need a VM or a WSL server.

The most valuable first build is a **WinForms CardioSys on .NET Framework 4.8 using native controls**. It is the most common hospital runtime, and the existing WinForms build only hosts a web page ([stress/REPORT.md](../stress/REPORT.md)). The second is an **invisible Dear PyGui CardioSys**, because it lets the OCR fallback that Citrix and RDP need be built and verified offline. The goal of the next phase is less about adding toolkits and more about giving winrpa about a dozen capabilities it lacks. A code search of `R/` and `src/` found no OCR, no LegacyIAccessible fallback, no VirtualizedItem realize, no integrity-level check, no Java Access Bridge client and no TextPattern reader. winrpa does already have image matching (`rpa_find_image`, `rpa_click_image`) and interactive-desktop checks.

## Six builds cover one access path; the gaps need four more

The existing suite is strong where it was aimed. Every build reaches 11 ok, 1 not found and 0 failed per round at chaos 0.3 and 0.4, with no event-log mismatches, and the runs found and fixed 11 winrpa bugs ([stress/REPORT.md](../stress/REPORT.md)). Those bugs include:

- ListView Invoke opening rows;
- modal-blocking pattern calls;
- owned windows missing from UIA;
- a dimmed-screen click guard;
- the WebView2 cross-process PID false positive, which the earlier framework survey had predicted from the code.

But every build gives winrpa either a full UIA tree or an open CDP port. Even the "WinForms" build is a menu and status bar around the Electron page, so **no native WinForms control has ever been driven**. The WPF grid does not virtualize. Every warning is either an owned `#32770`, a WPF overlay, or an in-page DOM modal. Every Save As is the shell's IFileDialog.

The coverage map below groups the uncovered forms by the six families asked for. "Expected view" is what a medium-integrity UIA client such as winrpa should see. Rows without a citation, and statements marked *(inference)*, are background knowledge or reasoning from the notes, not sourced findings.

### Covered (do not rebuild)

| Build | Access path proven |
|---|---|
| Electron | CDP for DOM, UIA for native dialogs |
| Raw Win32 C++ | Full UIA from the Win32 proxies; `#32770` dialogs |
| Lazarus LCL / Delphi 13 VCL | Partial UIA. TStringGrid and TSpeedButton are invisible and clicked at scaled offsets; VCL queries are about 5× slower than LCL ([stress/REPORT.md](../stress/REPORT.md)) |
| WPF .NET 10 | Full UIA in awkward shapes: overlays, popup-window menus, owned dialogs inside the main subtree |
| WinForms .NET 10 + WebView2 | CDP via launch flag, or UIA-only Chromium tree. The host's own controls were trivial |

### Microsoft-native forms not yet covered

| Form | Expected view | Failure mode worth testing |
|---|---|---|
| **WinForms on .NET Framework 4.8 (native controls)** | DataGridView reaches UIA "only through their support for Microsoft Active Accessibility" ([MS Learn](https://learn.microsoft.com/en-gb/Dotnet/framework/ui-automation/ui-automation-support-for-standard-controls)). Before 4.8.1 there is no TextPattern on TextBox or MaskedTextBox and no DateTimePicker ExpandCollapse ([MS Learn](https://learn.microsoft.com/en-us/dotnet/framework/whats-new/whats-new-in-accessibility)) | Cell values only through LegacyIAccessible. Off-screen rows have no bounds. The in-place editor exists only after BeginEdit. Behaviour flips with the `Switch.UseLegacyAccessibilityFeatures.N` AppContext switches ([MS Learn](https://learn.microsoft.com/en-us/dotnet/framework/whats-new/whats-new-in-accessibility)) |
| **WPF virtualized DataGrid (10k+ rows)** | "Only realized items are fully available" ([MS Learn](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-howto-retrieve-virtualized-item)) | A find for row 7,342 fails without ItemContainer → Realize → ScrollIntoView. With Recycling, a held element shows another row's data. Placeholders go stale when the viewport changes ([MS Learn](https://learn.microsoft.com/pl-pl/windows/win32/winauto/uiauto-workingwithvirtualizeditems)) |
| **WPF ↔ WinForms interop** (WindowsFormsHost / ElementHost) | Two providers meet at an HWND seam. A hosted WinForms ComboBox was "very painful to automate" ([SmartBear](https://community.smartbear.com/t5/TestComplete-Questions/Automate-Windows-Forms-controls-in-WPF-FormsHost/m-p/146905)) | Tab not crossing the seam; WPF popups as separate `HwndWrapper` windows; DPI mismatch offsets *(inference)* |
| **WinUI 3** (packaged and unpackaged) | ContentDialog is a Pane inside the window. Layouts are Pane. `NavigationViewItem` maps to ListItem with no AutomationId unless one is set. Cold MSIX launch takes several seconds ([Flawright](https://jerrettdavis.github.io/Flawright/guides/winui3.html)). Menus and combo boxes open in separate PopupHost windows ([microsoft-ui-xaml #12516](https://github.com/microsoft/microsoft-ui-xaml/issues/12516)) | A window-scoped search misses dropdowns. The overlay dialog is not `#32770`. AUMID launch returns a different PID. Ghost popups block input after a restore ([#11068](https://github.com/microsoft/microsoft-ui-xaml/issues/11068)) |
| **UWP (ApplicationFrameHost)** | The visible frame belongs to ApplicationFrameHost.exe, and `Windows.UI.Core.CoreWindow` belongs to the app ([SmartBear](https://community.smartbear.com/t5/TestComplete-Questions/Windows-10-apps/m-p/214419)) | The launch PID is wrong ([FlaUI #610](https://www.github.com/FlaUI/FlaUI/issues/610)). There is a race between ActivateApplication and OpenProcess ([MS Q&A](https://learn.microsoft.com/en-us/answers/questions/942879/iapplicationactivationmanager-race-condition)). The FileSavePicker belongs to another PID *(inference)* |
| **.NET MAUI (Windows)** | WinUI 3 underneath, plus MAUI's AutomationId mapping | `DisplayAlert` is an in-window ContentDialog *(inference)*. AutomationId fails on ContentView and Layout ([Telerik KB](https://www.telerik.com/maui-ui/documentation/knowledge-base/automated-tapping-dropdown-items-telerik-maui)) |
| **Owner-data ListView, MFC Feature Pack** | MSAA "does not expose list-view item text" supplied by callback, and hit-testing is pixel-based ([MS Learn](https://learn.microsoft.com/en-us/windows/win32/winauto/list-view-control)) | 50k items with empty Names. Text only via cross-process `LVM_GETITEMTEXT`, or OCR. Ribbon items are not HWNDs *(inference)* |
| **ActiveX in a form (AxHost, ATL CAxWindow), VB6** | AxHost is a Pane over the control's own HWND subtree. VB6 runtime is supported on Windows 11, but the IDE is not ([Microsoft](https://learn.microsoft.com/en-us/previous-versions/visualstudio/visual-basic-6/visual-basic-6-support-policy)) | Windowless VB6 labels invisible *(inference)*. 32-bit-only OCX ([MS Q&A](https://learn.microsoft.com/en-us/answers/a/12451312)) |
| **Office: Excel grid, VBA UserForm, Access forms** | Excel exposes UIA custom properties such as `CellFormula` and `TableFullRowCount` on M365 2102+ ([MS Learn](https://learn.microsoft.com/en-us/office/uia/excel/excelcustomproperties)) | Only the visible grid is realized. UserForm (`ThunderDFrame`) and Access controls are mostly windowless *(inference)*. COM is the reliable path |
| **Console (conhost) / Windows Terminal** | One text element with a shared UIA TextPattern provider ([terminal a11y doc](https://cdn05042023.gitlink.org.cn/folkslinux/windows-terminal/src/branch/main/doc/terminal-a11y-2023.md)) | No widgets. The Windows Terminal window's PID is not the console app's PID *(inference)* |

### Cross-platform toolkits not yet covered

| Form | Expected view | Failure mode worth testing |
|---|---|---|
| **Qt Widgets (PySide6)** | Native UIA since Qt 5.11 ([Qt](https://doc.qt.io/qt-6.2/accessible.html)). AutomationId is the `objectName` chain and stops at the first unnamed ancestor ([Qt source](https://contribute.qt-project.org/doc/d9/db4/qwindowsuiamainprovider_8cpp_source.html)) | Empty or truncated IDs. With `DontUseNativeDialog` the Save dialog is drawn by Qt inside the app's tree ([QFileDialog](https://doc.qt.io/qt-6/qfiledialog.html)) |
| **Qt Quick / QML** | Needs `Accessible.*` ([Qt](https://doc.qt.io/qt-6.11/qml-qtquick-accessible.html)) | Bare Rectangle+MouseArea is invisible. Narrator reads only the last Text ([QTBUG-108272](https://bugreports.qt.io/browse/QTBUG-108272)). A QML `Window` root is not recognised ([Qt forum](https://forum.qt.io/post/249307)) |
| **Flutter 3.47** | Semantics switch on only after `WM_GETOBJECT`. Native UIA sits behind `FLUTTER_ENGINE_USE_UIA`, which is off ([flutter_window.cc](https://api.flutter.dev/windows-embedder/flutter__window_8cc_source.html)). Exposed through MSAA/IAccessibleEx ([engine docs](https://flutter.googlesource.com/mirrors/flutter/+/HEAD/docs/platforms/desktop/windows/Accessibility-on-Windows.md)) | The first walk is empty. No Invoke, so DoDefaultAction is needed. `showDialog` is drawn in the canvas |
| **Avalonia / Uno (Skia)** | Full UIA peers ([Avalonia](https://docs.avaloniaui.net/docs/app-development/accessibility)). Uno 6.6 added Skia-on-Win32 peers ([Uno](https://platform.uno/docs/articles/features/accessibility/index.html)) | One HWND per window. Unrealized peers in virtual lists. Custom-rendered ECG control has no peer |
| **Java Swing/AWT** (and Compose, Oracle Forms) | One opaque `SunAwtFrame`. The Java Access Bridge (JAB) is "not enabled" by default ([Oracle](https://docs.oracle.com/en/java/javase/26/access/enabling-testing-java-access-bridge.html)) | Even JFileChooser and JOptionPane are Java-drawn, so the Save As has no UIA tree. UiPath's symptom is "the entire window is selected" ([UiPath](https://docs.uipath.com/studio/standalone/2026.10/user-guide/extension-for-java)) |
| **JavaFX** | Native UIA with Invoke, Value, Grid and Table patterns. AutomationId = `"JavaFX"+idCount++` ([WinAccessible.java](https://raw.githubusercontent.com/openjdk/jfx/master/modules/javafx.graphics/src/main/java/com/sun/glass/ui/win/WinAccessible.java)) | AutomationId drifts with creation order. `setId()` has no effect |
| **wxPython** | Native Win32 child HWNDs. wxGrid has only "basic accessibility" ([wxWidgets](https://wxwidgets.org/blog/2024/06/great-grid-upgrades)) | Native controls pass. The generic grid and wxDataViewCtrl are partial ([wx forum](https://forums.wxwidgets.org/viewtopic.php?p=197247)) |
| **Tkinter** (Tk 8.6.15 on py3.12, Tk 9.0.4 on py3.14) | No provider. MSAA arrives only in Tk 9.1 ([tcl-core](https://sourceforge.net/p/tcl/mailman/message/59245775)) | UIA sees nothing. Real child HWNDs may still take PostMessage *(inference)* |
| **CustomTkinter, Kivy, Dear PyGui, Dear ImGui** | Nothing. Kivy "doesn't work with standard application automation tools" ([kivy #2820](https://github.com/kivy/kivy/issues/2820)). ImGui UIs are "not discoverable by screen readers" ([vvvv](https://forum.vvvv.org/t/making-screen-reader-accessible-ui/22777)) | Pure fallback: keyboard, OCR, template matching, clipboard readback |
| **GTK 3 / GTK 4.18+** | GTK 3 has no Windows accessibility ([GNOME](https://discourse.gnome.org/t/question-gtk3-and-gtk4-how-broken-is-accessibility-on-non-linux-platforms/5981)). GTK 4.18 has an AccessKit backend ([GNOME](https://discourse.gnome.org/t/an-accessibility-update/28809)) if built with it ([Gajim MR](https://dev.gajim.org/gajim/gajim/-/merge_requests/1157)) | Invisible versus partial. AccessKit "doesn't yet support all possible widget types" ([AccessKit](https://github.com/AccessKit/accesskit)) |
| **Textual TUI** | Text cells in a terminal TextPattern | "Find text then click a character cell" |

### Embedded browsers and web wrappers not yet covered

| Form | Expected view | Failure mode worth testing |
|---|---|---|
| **CefSharp WinForms / WPF** | CDP only if the app sets `CefSettings.RemoteDebuggingPort`. The command-line flag "does not work" ([Ranorex](https://supportdesk.ranorex.com/hc/en-us/articles/22467515213853-Testing-of-CEF-applications)) | No port means UIA only. CefSharp.Wpf showed up as an image even with the flag ([SO archive](https://kaweah.freedombox.rocks/kiwix/stackoverflow.com_en_all_2023-11/questions/71226559/ui-automation-of-cefsharp-window-not-possible)) |
| **Tauri 2, Wails v3, Neutralinojs** | All use system WebView2. CDP comes through `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS` or the HKCU policy, with one shared port per process ([MS Learn](https://learn.microsoft.com/en-us/microsoft-edge/webview2/how-to/debug-visual-studio-code)) | Port collisions ([Ranorex](https://support.ranorex.com/hc/en-us/articles/38109878149137)). Unknown whether release builds (`AreDevToolsEnabled=false`) honour the injected port. Host processes have new names |
| **Qt WebEngine (PySide6 addon, installed)** | Chromium inside a Qt window *(inference: CDP via `QTWEBENGINE_REMOTE_DEBUGGING`, unsourced)* | A third Chromium-embedding model with a different PID tree |
| **MAUI Blazor Hybrid** | WebView2 inside a WinUI 3 host *(inference)* | CDP plus WinUI popups in one app |
| **MSHTML WebBrowser, HTA, Edge IE mode** | MSAA/UIA through the proxy. No CDP. IE mode is supported "through at least 2029" ([MS Lifecycle](https://learn.microsoft.com/en-us/lifecycle/faq/internet-explorer-microsoft-edge)) | Weak names. The DOM is reachable only via `WM_HTML_GETOBJECT` ([CodeGuru](https://www.codeguru.com/network/auto-testing-browser-control-applications/)). VBScript HTAs are on a deprecation clock ([MS blog](https://techcommunity.microsoft.com/blog/Windows-ITPro-blog/vbscript-deprecation-timelines-and-next-steps/4148301)) |
| **HTML `<canvas>` app** | CDP sees one canvas element *(inference)* | Isolates "pixels inside a DOM" from remote-desktop variables |

### Remote, legacy and pixel-only delivery not yet covered

| Form | Expected view | Failure mode worth testing |
|---|---|---|
| **RDP / RemoteApp / Citrix / Horizon / AVD** | Power Automate "can access only the image of the desktop of the remote machine" ([MS Learn](https://learn.microsoft.com/en-us/power-automate/desktop-flows/virtual-desktops)) | Title lookup succeeds and every element query fails *(inference)*. A minimised RDP window stops rendering ([MS Learn](https://learn.microsoft.com/en-us/troubleshoot/power-platform/power-automate/desktop-flows/ui-automation/uipi-issues)). DPI offsets ([UiPath](https://docs.uipath.com/studio/standalone/2023.4/user-guide/known-issues-and-limitations-citrix)) |
| **VNC, noVNC, Guacamole** | One opaque viewer window, or one HTML canvas ([Guacamole](https://guacamole.apache.org/doc/gug/guacamole-docker.html)) | Keystrokes go in, nothing can be read back except by OCR |
| **TN3270/5250 green screens** | Industry drives these through the emulator API, not UIA. s3270 is "displayless … for writing screen-scraping scripts" ([x3270](https://dyn.manpages.debian.org/bullseye/s3270/s3270.1.en.html)) | A 24×80 field buffer. wc3270 adds a conhost TextPattern route |
| **GPU viewports** (DirectX/OpenGL, DICOM image panes) | One surface, no tree ([UiPath OCR](https://docs.uipath.com/studio/standalone/latest/user-guide/ocr-activities)) | Template matching breaks at 125/150% DPI and in dark themes *(inference)* |

### Privilege and OS surfaces not yet covered

| Form | Expected view | Failure mode worth testing |
|---|---|---|
| **Elevated target (UIPI)** | A medium-IL client "cannot access elevated … process UI" ([MS Learn](https://learn.microsoft.com/windows/win32/winauto/uiauto-securityoverview)) | SendInput and PostMessage blocked. Power Automate reports "can only send commands to applications of the same or lower elevation" ([MS Learn](https://learn.microsoft.com/en-us/troubleshoot/power-platform/power-automate/desktop-flows/ui-automation/uipi-issues)) |
| **UAC secure desktop, lock screen, session 0** | Unreachable by design ([MS Learn](https://learn.microsoft.com/windows/win32/winauto/uiauto-securityoverview)) | winrpa must detect this and stop, not time out |
| **Tray, toasts, out-of-process pickers** | explorer.exe and ShellExperienceHost are generally UIA-reachable *(inference, unsourced)* | The dialog belongs to a third PID |

## The gaps force about a dozen new winrpa capabilities

The coverage map turns into an engineering list once each failure mode is matched to the winrpa feature it would force. The table pairs each capability with the cheapest prototype that exercises it first. That gives the task list a second ordering rule beyond hospital relevance: **build the target that forces a new capability first, then reuse it on the costlier targets.**

| Capability winrpa lacks today | Forced by | First (cheapest) prototype |
|---|---|---|
| **OCR text find and readback** (`Windows.Media.Ocr` returns words with boxes ([MS Learn](https://learn.microsoft.com/uwp/api/windows.media.ocr.ocrengine)); Tesseract 5.5.x as fallback ([UB Mannheim](https://github.com/UB-Mannheim/tesseract/releases))) | RDP, Citrix, VNC, ImGui, Kivy, CustomTkinter, Swing without JAB, owner-drawn cells | Dear PyGui CardioSys |
| **Lazy-tree wake-up**: touch the root, poll until the child count is above 0, re-walk | Flutter, WebView2/Chromium, egui, GTK 4 AccessKit | Flutter CardioSys |
| **LegacyIAccessible fallback** (`DoDefaultAction`, `accValue`) | Flutter, WinForms netfx DataGridView, VB6, MSForms | WinForms net48 |
| **Virtualized-item realize** (ItemContainer → Realize → ScrollIntoView) and stale-identity checks | WPF and WinUI grids, Avalonia, MAUI CollectionView, Excel | WPF 20k-row mode |
| **UIPI fast-fail** (compare token integrity levels) | Elevated targets | Elevated twin of the Win32 build |
| **Java Access Bridge backend** (`windowsaccessbridge-64.dll` is in JDK 25's `bin`, local probe) | Swing, AWT, Compose, Oracle Forms | Swing CardioSys |
| **AUMID launch and ApplicationFrameHost PID mapping** | UWP, packaged WinUI 3 | WinUI 3 packaged |
| **Popup-host and in-window overlay dialog detection** | WinUI PopupHost, ContentDialog, Flutter `showDialog`, QML Dialog, Avalonia | WinUI 3 |
| **WebView2 CDP port injection** (env var or policy, collision handling) | Tauri, Wails, Neutralino, MAUI Blazor | Tauri release build |
| **TextPattern buffer reader** and character-cell clicks | conhost, Windows Terminal, Textual, wc3270 | Textual CardioSys |
| **s3270 scripting backend** | 3270 green screens | TK4- + s3270 |
| **MSHTML COM bridge** (`IHTMLDocument2`) | WebBrowser, HTA, IE mode | WinForms net48 WebBrowser |
| **Cross-process `LVM_GETITEMTEXT`** | Owner-data ListViews | Win32 50k-row ListView |

There is also a runner change that has to come first. `cis_do_one()` in `stress/R/common.R` calls `cis_save_as(ctx, target)` unconditionally, so every adapter assumes the shell's IFileDialog. Swing, Dear PyGui and Qt-non-native builds need an `ad$save_as` hook. Main-window lookup uses `rpa_window(title, pid = ctx$pid)`. That breaks when the frame's PID differs from the sign-in window's PID, as it does under ApplicationFrameHost or in Windows Terminal.

## Prioritized task list

Ordering within each tier weighs three things. The first is hospital relevance, taken from the earlier survey, which ranked the targets as embedded Chromium, then Citrix/RDP, then .NET WinForms/WPF, then IE mode, Java and terminals. The second is how many new capabilities a target forces. The third is setup cost.

Every prototype follows the CardioSys contract in `stress/DESIGN.md`:

- it reads `stress/data/procedures.csv` and takes the `--chaos`, `--seed` and `--fast` arguments;
- it runs login, splash, search, record tabs, the three warnings and the Save As export;
- it writes a small valid PDF;
- it writes the event log that `cis_cross_check()` reads;
- it uses the `"CardioSys — <Toolkit>"` title.

Each prototype gets an adapter `stress/R/<toolkit>.R` that returns `search`, `open`, `tab`, `export` and `home`, plus `answer_inpage` where needed. The runner also needs entries in `cis_titles`, `cis_shortcuts`, `exe_of()` and `launch/make_shortcuts.ps1`.

**Standard pass (S-pass)** is a proposal built on the existing results format. The criteria are:

- at chaos 0, 0.3 and 0.4, each run with seeds 31, 9 and 21, every round ends 11 ok / 1 not found / 0 failed;
- 0 event-log mismatches, all PDFs start `%PDF-`, and 0 dialogs fall outside the known list;
- no step needs more than one retry;
- run at least 9 rounds (about 100 found rows) per build and condition, so the 95% upper bound on failure rate is about 3.7% *(inference: rule of three, 3/n)*.

Today's 1–2 rounds (12–24 rows) can only bound failure below roughly 14–25% *(inference, computed)*.

**Fallback pass (F-pass)** is for targets where UIA is blind. It keeps the same outcome criteria, but every action must be verified by a readback through the fallback channel (OCR, JAB or the screen buffer). The run must have 0 silent wrong outcomes, and every failure must leave a screenshot and OCR or JAB dump.

**Expected-fail pass (X-pass)** is for targets winrpa cannot drive by design. winrpa must stop within 5 s with a classed error naming the cause, never a timeout chain.

### Tier 1: build now with nothing further to install

- [ ] **0. Runner prerequisites.**
  - Add three adapter hooks: `ad$save_as` (defaults to `cis_save_as`), `ad$launch` (shortcut, exe, or AUMID) and `ad$verify(ctx, step)` (fallback readback).
  - Record an `access_path` column (uia / cdp / jab / ocr / textbuffer) in `summary.csv`.
  - Add a `--rounds-min 9` mode.
  - Pass when the six existing builds still meet S-pass unchanged.

- [ ] **1. WinForms on .NET Framework 4.8 with native controls**, the highest-relevance gap.
  - **Build** one C# source three ways:
    - SDK-style `<TargetFramework>net48</TargetFramework><UseWindowsForms>true</UseWindowsForms>`, then `dotnet build -c Release`. The v4.8 targeting pack is present (local probe). If reference assemblies don't resolve, add the pre-approved `Microsoft.NETFramework.ReferenceAssemblies` NuGet.
    - The same source as net48 with `Switch.UseLegacyAccessibilityFeatures` through `.4=true` in `app.config`, approximating a 2015-era app.
    - The same source as `net10.0-windows`.
    - A fully offline fallback is `C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe /t:winexe …`, but it is C# 5 only (local probe).
  - **UI:** DataGridView with 10k rows, DateTimePicker, MaskedTextBox for the procedure number, ToolStrip dropdown for Export, TabControl, MessageBox warnings, SaveFileDialog.
  - **Adapter** `winforms.R`:
    - AutomationId comes from the control `Name`.
    - Read grid cells via ValuePattern, falling back to LegacyIAccessible.Value.
    - Open rows by mouse (fix #1 already covers Invoke semantics).
  - **Stress:**
    - find a row beyond the visible area;
    - edit a cell, which needs F2 before the TextBox exists;
    - set a value in the MaskedTextBox and check that it does not bypass the mask;
    - expand the DateTimePicker;
    - chaos 0.4 plus `--answer-no-once`.
  - **Pass:** S-pass on all three variants, plus a diff report of UIA trees across them.
  - **Forces:** LegacyIAccessible fallback, `rpa_read_table` over MSAA-only grids, off-screen row scrolling.

- [ ] **2. Dear PyGui CardioSys (invisible) to bootstrap the OCR fallback.**
  - **Build:** `C:\Users\lauye\winrpa-tools\pygui\Scripts\pythonw.exe cardiosys_dpg.py`, started from a `.lnk`. Everything is drawn, including the file dialog.
  - **Adapter** `pixel.R`:
    - keyboard-first flow;
    - `rpa_find_image` for icons;
    - new `rpa_ocr()` and `rpa_click_text()` on `Windows.Media.Ocr`;
    - text fields verified by Ctrl+A, Ctrl+C clipboard readback.
  - **Stress:** chaos warnings appear at random positions; DPI 100/125/150% (needs approval, see the cross-cutting tasks); dark versus light theme flag in the app; window partly off-screen.
  - **Pass:** F-pass at chaos 0.3. OCR word accuracy of 99% or better on CardioSys labels. p95 action under 2 s.
  - **Forces:** the OCR engine. Resolve first whether `Windows.Media.Ocr` needs package identity from `Rscript.exe` (a conflict, see below). Also forces a screenshot-diff "did anything change" check.

- [ ] **3. Java Swing CardioSys with JAB off and on.**
  - **Build:** `"C:\Program Files\Eclipse Adoptium\jdk-25.0.4.7-hotspot\bin\javac.exe" CardioSysSwing.java`. Run with that JDK's `java.exe`, because `java` on PATH is 1.8 and `javac` on PATH is JDK 21 (local probe). Package with `jpackage --type app-image`.
  - **UI:** JTable, JTabbedPane, JOptionPane warnings, JFileChooser Save.
  - **Runs:**
    - (a) JAB off: drive with the item 2 pixel adapter;
    - (b) `jabswitch -enable`, which changes a per-user accessibility setting and **needs approval**. Restart the app and use `jaccessinspector` as the oracle ([Oracle](https://docs.oracle.com/en/java/javase/26/access/enabling-testing-java-access-bridge.html)).
  - **Adapter** `swing.R`: a JAB client over `windowsaccessbridge-64.dll`, either as a small C shim in `src/` or modelled on `java-access-bridge-wrapper` ([PyPI](https://pypi.org/project/java-access-bridge-wrapper/0.9.7)). Swing Save needs `ad$save_as`.
  - **Pass:** F-pass for (a), S-pass for (b). X-pass if JAB is requested but disabled: a clear "JAB not enabled; restart app" error.
  - **Forces:** the JAB backend, Java-drawn dialogs, and detecting "the entire window" as one element.

- [ ] **4. WPF virtualization mode** (extend the existing `CardioSysWpf`).
  - **Build:** add `--rows 20000`, `EnableRowVirtualization=True`, `VirtualizationMode=Recycling`, and a grouping variant with `IsVirtualizingWhenGrouping`. Keep virtualization off as the control. Build with `dotnet build`.
  - **Adapter:** extend `wpf.R` with `rpa_find_item(container, property, value)` that runs ItemContainer, then Realize, then ScrollIntoView ([MS Learn](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-howto-retrieve-virtualized-item)).
  - **Stress:**
    - search lands on row 7,342;
    - scroll, then reuse a held element: it must detect a recycled row whose name no longer matches;
    - sort mid-run to invalidate placeholders.
  - **Pass:** S-pass, 0 stale-identity clicks, and `rpa_read_table` returns all 20k rows or errors explicitly. It must never return just the visible slice.
  - **Forces:** VirtualizedItem realize, element revalidation, CacheRequest batching. The REPORT notes that winrpa does not yet batch UIA calls through a cache request.

- [ ] **5. Elevated twin (UIPI).**
  - **Build:** copy the Win32 and WPF builds and add `<requestedExecutionLevel level="requireAdministrator"/>`. Every launch raises a UAC prompt **the user must approve (admin)**.
  - **Runs:**
    - medium-IL R against the elevated target, which must reach X-pass;
    - elevated R against the elevated target, which must reach S-pass;
    - an elevated host's Save As.
  - **Pass:** X-pass in 5 s or less with class `winrpa_uipi`, in place of the current timeouts.
  - **Forces:** an integrity-level comparison before the first action, and documenting UIAccess as unsupported. UIAccess needs signing and a Program Files install ([Old New Thing](https://devblogs.microsoft.com/oldnewthing/?p=5843)).

- [ ] **6. Legacy MSHTML: WinForms net48 `WebBrowser` plus an HTA.**
  - **Build:** net48 WinForms hosting `System.Windows.Forms.WebBrowser` on the Electron CardioSys page. Also `C:\Windows\System32\mshta.exe cardiosys.hta` (present, local probe), with JScript rather than VBScript.
  - **Adapter:** UIA over the `Internet Explorer_Server` proxy first. An optional `IHTMLDocument2` bridge comes through `WM_HTML_GETOBJECT`.
  - **Stress:** `alert()` and `confirm()`, which are MSHTML dialogs; a file download Save As; chaos 0.4.
  - **Pass:** S-pass over UIA.
  - **Forces:** recognising the MSHTML host, a no-CDP route, and the click guard on `Internet Explorer_Server`.
  - Edge IE mode is a later variant because it changes an Edge setting (**needs approval**).

- [ ] **7. PySide6: Qt Widgets, QML, and Qt WebEngine.**
  - **Build:** run the scripts from the `pygui` venv. Make three apps from one data layer:
    - `cardiosys_qtwidgets.py` (QTableView, QTabWidget, QMessageBox, `QFileDialog.getSaveFileName`, QPdfWriter);
    - `cardiosys_qml.py` using Qt Quick Controls;
    - `cardiosys_qtweb.py` with a QWebEngineView over the Electron page.
  - **Variants:**
    - objectName set everywhere versus nowhere;
    - QML Controls versus bare Rectangle+MouseArea, each with and without `Accessible.name`;
    - QML `Window` root versus `ApplicationWindow` root;
    - `DontUseNativeDialog` on and off.
  - **Adapter** `qt.R`: Name + ControlType + path when IDs are absent. Qt-drawn Save needs `ad$save_as`.
  - **Pass:** S-pass for Widgets and accessible QML. F-pass for bare QML. For WebEngine, S-pass over UIA, and over CDP if the env-var route works.
  - **Forces:** selectors that don't depend on AutomationId, in-tree Save dialogs, and a third Chromium-embedding PID model.

- [ ] **8. Win32 owner-data ListView (50k rows) plus an ATL ActiveX host plus WinForms AxHost.**
  - **Build:** from a VS 18 x64 Developer prompt, `cl /EHsc lv.cpp user32.lib comctl32.lib`. It uses `LVS_REPORT|LVS_OWNERDATA`, `LVN_GETDISPINFO`, and `NM_CUSTOMDRAW` status icons.
  - **ActiveX:** an ATL `CAxWindow` dialog hosting `Shell.Explorer`. WinForms net48 x86 hosting a wrapper made by `"…\NETFX 4.8 Tools\AxImp.exe" C:\Windows\System32\wmp.dll`. AxImp is present (local probe).
  - **Stress:** find a row by text with an empty MSAA Name; read a cell that is drawn but not exposed; enumerate time across 50k children.
  - **Pass:** S-pass using `LVM_GETITEMTEXT` (with `VirtualAllocEx` marshalling) or OCR. The enumeration time for 50k rows is reported.
  - **Forces:** cross-process ListView text, owner-draw OCR, and AxHost subtree boundaries.

- [ ] **9. Mixed hosting: WPF hosting WinForms, and WinForms hosting WPF.**
  - **Build:** `dotnet new wpf` with `<UseWindowsForms>true</UseWindowsForms>` and a `WindowsFormsHost` containing a DataGridView, ComboBox and DateTimePicker. The reverse is `dotnet new winforms` with `<UseWPF>true</UseWPF>` and an ElementHost containing a WPF DataGrid and Popup. Build each as net48 too.
  - **Stress:** Tab across the seam, open the hosted ComboBox, open a WPF popup from ElementHost, and use a per-monitor DPI mismatch.
  - **Pass:** S-pass.
  - **Forces:** walking trees across provider seams, and popup windows owned by the host.

- [ ] **10. Flutter CardioSys.**
  - **Build:** `flutter create --platforms=windows cardiosys_flutter`, then `flutter build windows --release`. Check whether the output lands in `build\windows\runner\Release` or `build\windows\x64\runner\Release` (the sources conflict).
  - To stay offline, write the Save dialog as a method channel in the C++ runner instead of `file_selector`, and write the PDF by hand. The plugins need a pub.dev fetch (**needs approval**).
  - **Variants:** with and without `Semantics(identifier:)`; icon-only buttons; a `CustomPaint` ECG strip.
  - **Adapter** `flutter.R`: `ElementFromHandle` on `FLUTTERVIEW`, wake and re-walk, DoDefaultAction, focus plus SendInput for text, and in-tree dialog detection.
  - **Pass:** S-pass. Report the wake-up latency (first `WM_GETOBJECT` to child count above 0).
  - **Forces:** lazy-tree wake-up and the LegacyIAccessible path.

- [ ] **11. wxPython, Tkinter (Tk 8.6 versus 9.0), and CustomTkinter.**
  - **Build:** wx (`wx.ListCtrl` native plus `wx.grid.Grid`, native `wx.FileDialog`) from the `pygui` venv. Run the same Tkinter script under `py -3.12` (Tk 8.6.15) and `py -3.14` (Tk 9.0.4). Run CustomTkinter from the venv.
  - **Adapter:** UIA for wx, PostMessage and HWND for Tk *(inference: real `TkChild` HWNDs)*, and the pixel adapter for CustomTkinter.
  - **Pass:** S-pass for wx native controls and F-pass for wxGrid, Tk and CustomTkinter. Native Tk dialogs should be UIA-visible *(inference)*.
  - **Forces:** generic-control fallbacks, and a free check of Tk 8.6 against 9.0.

- [ ] **12. Textual TUI and console CardioSys.**
  - **Build:** `pygui\Scripts\python.exe cardiosys_tui.py`. Add a `dotnet new console` menu-loop twin.
  - **Runs:** under conhost and under Windows Terminal 1.25. Switching the default terminal is a user setting change (**needs approval**). You can avoid it by launching `wt.exe` or `conhost.exe` explicitly *(inference)*.
  - **Adapter** `tui.R`: `rpa_text_read()` over TextPattern, keystrokes, and a character-cell to pixel mapping for clicks. Find the PID through the console process, not the window.
  - **Pass:** S-pass with screen-text readback.
  - **Forces:** the TextPattern reader, and PID mapping when a terminal host owns the window.

- [ ] **13. Excel COM versus Excel UI.**
  - **Build:** a PowerShell or R COM script that opens `CardioSys.xlsx`, filters it, and runs `ExportAsFixedFormat(0, path)`. Its twin drives the same flow through Name Box, Backstage and Save As.
  - **VBA UserForm variant:** needs "Trust access to the VBA project object model", a security setting that **needs approval**. Alternatively, author it once by hand.
  - **Pass:** S-pass for UI-driven. For read verification, the UIA custom properties (`CellFormula`, `TableFullRowCount`) must equal the COM values.
  - **Forces:** Backstage (a non-dialog full-window surface), the virtualized DataItem grid, and windowless MSForms.

- [ ] **14. HTML `<canvas>` CardioSys** (cheap, reuses Electron).
  - **Build:** a canvas-only page loaded in the existing Electron build.
  - **Adapter:** CDP for page load only, then OCR and SendInput.
  - **Pass:** F-pass.
  - **Forces:** separating "DOM present, content absent" from remote-desktop variables.

### Tier 2: one restore or a small install

- [ ] **15. WinUI 3, packaged and unpackaged.** Uses NuGet (pre-approved).
  - **Build:**
    - `dotnet new install Microsoft.WindowsAppSDK.WinUI.CSharp.Templates`, then `dotnet new winui-navview -n CardioSysWinUI`;
    - add a TabView record and a `winui-dialog` ContentDialog for warnings;
    - `dotnet run` gives a packaged loose-layout registration with AUMID launch ([MS blog](https://devblogs.microsoft.com/ifdef-windows/introducing-dotnet-new-templates-for-winui/)). Developer Mode is on (local probe);
    - the unpackaged twin is `dotnet publish -c Release -r win-x64 -p:WindowsPackageType=None -p:WindowsAppSDKSelfContained=true -p:SelfContained=true` ([MS Learn](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/unpackage-winui-app)).
  - **Adapter** `winui.R`:
    - `ad$launch` through `shell:AppsFolder\<PFN>!App`, then map the PID by window;
    - enumerate PopupHost top-level windows owned by the main window;
    - detect the ContentDialog as an in-window Pane.
  - **Stress:**
    - ComboBox dropdown;
    - TabView tear-out, which creates a new top-level window *(inference)*;
    - minimise and restore, then click (ghost popups);
    - cold-start launch timing.
  - **Pass:** S-pass on both builds.
  - **Forces:** AUMID launch and popup and overlay detection.

- [ ] **16. CefSharp WinForms and WPF, debugging port on and off.** Uses NuGet (`CefSharp.WinForms`, `CefSharp.Wpf.NETCore`). The CEF binaries are about 100–200 MB (unsourced).
  - **Variants:** `CefSettings.RemoteDebuggingPort` set versus unset, crossed with `--force-renderer-accessibility` on versus off.
  - **Pass:** S-pass over CDP when the port is set. S-pass over UIA for WinForms without a port. F-pass for WPF offscreen without a port.
  - **Forces:** "CDP only if the vendor enabled it" detection, and the image fallback for Chromium rendered offscreen.

- [ ] **17. UWP on .NET 9/10.** Uses NuGet plus a one-time project creation in the VS 18 IDE, using "UWP Blank App", not ".NET Native" ([MS Learn](https://learn.microsoft.com/windows/uwp/dotnet-native/modernize-uwp-apps-with-dotnet)).
  - **Build:** `MSBuild.exe CardioSysUwp.csproj -p:Configuration=Release -p:Platform=x64 -restore`, then `Add-AppxPackage -Register …\AppxManifest.xml`.
  - **Stress:** match the ApplicationFrameWindow by title and descend to CoreWindow; minimise and suspend, then resume; FileSavePicker belonging to another PID.
  - **Pass:** S-pass.
  - **Forces:** ApplicationFrameHost PID mapping. Extend the click guard's existing `ApplicationFrameWindow` exemption.

- [ ] **18. Avalonia and Uno (Skia).** Uses NuGet templates.
  - **Build:** `dotnet new install Avalonia.Templates; dotnet new avalonia.mvvm -o CardioSys.Avalonia` ([Avalonia](https://docs.avaloniaui.net/docs/get-started/install)), and `dotnet new install Uno.Templates; dotnet new unoapp -preset=blank -o CardioSys.Uno` ([Uno](https://platform.uno/docs/articles/get-started-dotnet-new.html)). Port the WPF XAML.
  - **Variants:** AutomationId on versus off; a 20k-row virtual list; a custom-rendered ECG control; Uno Skia head versus WinAppSDK head.
  - **Pass:** S-pass.
  - **Forces:** unrealized peers and single-HWND trees.

- [ ] **19. MAUI Windows and MAUI Blazor Hybrid.** Uses NuGet for WindowsAppSDK and Win2D. The MAUI 10.0.20 packs are already offline (local probe).
  - **Build:** `dotnet new maui -n CardioSysMaui` and `dotnet new maui-blazor`, keeping only `net10.0-windows10.0.19041.0`. Publish with `-p:WindowsPackageType=None` ([MS Learn](https://learn.microsoft.com/en-us/dotnet/maui/windows/deployment/publish-unpackaged-cli)).
  - **Pass:** S-pass.
  - **Forces:** AutomationId propagation through MAUI, and CDP into WebView2 inside a WinUI host.

- [ ] **20. Tauri 2 release build.** Rust and tauri-cli were installed today. Fetching crates from crates.io **needs approval**.
  - **Build:** run `C:\Users\lauye\.cargo\bin\cargo.exe tauri init` over the Electron page, then `cargo tauri build`.
  - **Runs:** with `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=N` set only in the child's environment, and without it.
  - **Pass:** S-pass over CDP if the port opens. Otherwise S-pass over UIA and a recorded finding that release builds block CDP.
  - **Forces:** port injection, collision handling, and new host process names.

- [ ] **21. Wails v3 and Neutralinojs** (lower marginal value). Go 1.27.5 meets Wails' Go 1.26+ requirement ([Wails](https://v3.wails.io/quick-start/installation/)).
  - **Fetches (need approval):** `go install github.com/wailsapp/wails/v3/cmd/wails3@v3.0.0`, and `npm i -g @neutralinojs/neu`, `neu create`, `neu build --release` ([neu CLI](https://neutralino.js.org/docs/cli/neu-cli)).
  - **Pass:** S-pass over UIA and CDP.
  - **Forces:** different WebView2 host and IPC process models.

- [ ] **22. JavaFX.** The OpenJFX SDK **needs approval**; it is GPL with the Classpath exception ([openjfx.io](https://openjfx.io/)).
  - **Build:** `javac --module-path <sdk>\lib --add-modules javafx.controls CardioSysFX.java`.
  - **Stress:** open the same Alert twice and check that the AutomationId drifts.
  - **Pass:** S-pass using Name + ControlType + path. A selector built on AutomationId must fail the drift test.
  - **Forces:** an AutomationId stability heuristic (flag counters such as `JavaFX\d+`).

- [ ] **23. MFC Feature Pack.** Needs the `Microsoft.VisualStudio.Component.VC.ATLMFC` component, which **needs approval and admin** ([MS Learn](https://learn.microsoft.com/en-us/visualstudio/install/workload-component-id-vs-build-tools)).
  - **Build:** `setup.exe modify --installPath "C:\Program Files\Microsoft Visual Studio\18\Community" --add Microsoft.VisualStudio.Component.VC.ATLMFC`, then `cl /D_AFXDLL /MD`.
  - **UI:** CMFCRibbonBar, CMFCPropertyGridCtrl, owner-draw CMFCButton.
  - **Pass:** S-pass or F-pass on the ribbon.
  - **Forces:** partial MSAA on ribbons, and BM_CLICK semantics on owner-draw buttons.

- [ ] **24. VB6-style app through twinBASIC Community Edition** (**needs approval**). It is free and allows commercial use ([nolongerset](https://nolongerset.com/twinbasic-update-june-30-2026/)).
  - **UI:** windowless Labels, a FlexGrid-style grid, a 32-bit build.
  - **Pass:** F-pass on labels.
  - **Forces:** windowless-control handling and MSAA-only VB6 forms.

- [ ] **25. Access forms.** The Microsoft 365 Access Runtime is free but **needs approval and admin**. Coexistence with Click-to-Run is unverified ([Microsoft Support](https://support.microsoft.com/en-us/office/185c5a32-8ba9-491e-ac76-91cbe3ea09c9)). The runtime cannot design forms, so a pre-authored `.accdb` is required.
  - **Pass:** F-pass.
  - **Forces:** near-empty trees beyond the active control *(inference)*.

- [ ] **26. Kivy** (optional; pip **needs approval**). Gives a second invisible toolkit with OpenGL rendering, for checking the pixel adapter.

### Tier 3: needs a VM, server or large install

- [ ] **27. mstsc to xrdp in WSL (pixels-only RDP).** Install `xrdp` and Xfce in the WSL Ubuntu distro (**needs approval**; sudo in WSL). Move it to port 3390 and connect with `mstsc /v:localhost:3390` ([Arm guide](https://learn.arm.com/learning-paths/laptops-and-desktops/wsl2/rdp/)).
  - **Target:** the Electron or Flutter Linux build, or a Wine-run Win32 build, inside the session.
  - **Stress:**
    - window found but no elements, which must reach X-pass with a "remote session: pixels only" diagnosis;
    - then F-pass through OCR;
    - minimise mstsc mid-run;
    - change the session resolution.
  - **Caveat:** dropped sessions have been reported ([pipedot](https://pipedot.org/6PC0N)).
  - **Forces:** detecting remote clients, and OCR under compression artefacts.

- [ ] **28. TigerVNC, noVNC and Guacamole.**
  - TigerVNC server in WSL with a Windows TigerVNC viewer.
  - noVNC/websockify in front of it in Chrome. This is the canvas case, where CDP sees only a `<canvas>`.
  - Guacamole 1.6.0 through Docker Engine in WSL, using `guacamole/guacd` ([Apache](https://guacamole.apache.org/doc/gug/guacamole-docker.html)).
  - All **need approval**. Bind everything to 127.0.0.1 with passwords.
  - **Pass:** F-pass.

- [ ] **29. VirtualBox with a Windows 11 Enterprise evaluation VM.**
  - **Install (needs approval and admin):** VirtualBox 7.2 base (GPLv3), without the PUEL Extension Pack ([Oracle](https://docs.oracle.com/en/virtualization/virtualbox/7.2/licensing/index.html)). The 90-day Enterprise evaluation ISO was about 5.8 GB for 23H2 and needs registration ([Evaluation Center](https://www.microsoft.com/en-us/evalcenter/evaluate-windows-11-enterprise)).
  - **Runs:**
    - (a) real RDP from the Home host through a NAT forward on 127.0.0.1;
    - (b) RemoteApp-style seamless windows, if Enterprise single-session can publish them (unverified);
    - (c) **winrpa inside the guest as an "in-session agent"**, the model Power Automate and UiPath use ([MS Learn](https://learn.microsoft.com/en-us/power-automate/desktop-flows/virtual-desktops));
    - (d) RDP disconnect and minimise.
  - **Pass:** S-pass for (c), F-pass for (a), and X-pass with a diagnosis for (d).
  - **Caveat:** VirtualBox alongside WSL2 or VBS can be slow or conflict *(inference, verify before install)*.

- [ ] **30. Green screen: TK4- MVS 3.8j with wc3270 and s3270.**
  - **Install (needs approval):** TK4- unzips to about 500 MB and starts with `MVS.BAT` on `localhost:3270` ([Los Rios guide](https://power.arc.losrios.edu/~auyeunt/teaches/modules/0331/module.html)). Licence status is unconfirmed.
  - **CardioSys stand-in:** a TSO CLIST or ISPF-free panel flow, or a lookup in a synthetic dataset *(inference)*.
  - **Adapter:** an s3270 scripting backend from R over stdin/stdout, and wc3270 through the conhost TextPattern.
  - **Pass:** S-pass through s3270.
  - **Forces:** a screen-buffer backend.

- [ ] **31. GTK 3 versus GTK 4 through MSYS2** (**needs approval**). Install with `pacman -S mingw-w64-ucrt-x86_64-gtk4` (4.22.4-1) ([MSYS2](https://packages.msys2.org/base/mingw-w64-gtk4)) plus PyGObject. Whether the build has AccessKit enabled is unconfirmed.
  - **Pass:** F-pass for GTK 3, S-pass or F-pass for GTK 4.
  - **Value:** low unless a target lab tool is GTK-based.

- [ ] **32. Citrix, Horizon and AVD.** No free self-hostable option was found. Defer these, and treat items 27–29 as the proxy.

### Cross-cutting environmental stress (run against every passing build)

- [ ] **E1. DPI.**
  - Run winrpa's client thread under each `SetThreadDpiAwarenessContext` mode. Run targets manifested as Unaware, System and PMv2 ([MS Learn](https://learn.microsoft.com/en-us/windows/win32/hidpi/high-dpi-desktop-application-development-on-windows)). Neither needs approval.
  - Changing the system scale to 125, 150 or 200% while an app runs **needs approval**.
  - **Metric:** click-offset error in pixels.
  - **Pass:** S-pass at each scale.
  - UIA "does not use logical coordinates" ([MS Learn](https://learn.microsoft.com/cs-cz/windows/win32/winauto/uiauto-screenscaling)).
- [ ] **E2. CPU throttle via a job object.**
  - The runner launches the target into a job with `JOB_OBJECT_CPU_RATE_CONTROL_HARD_CAP` at 10%, 25% and 50% (`CpuRate` = percent × 100) ([MS Learn](https://learn.microsoft.com/en-us/windows/win32/api/winnt/ns-winnt-jobobject_cpu_rate_control_information)).
  - No admin is needed for a child it creates *(unverified)*.
  - **Pass:** S-pass at 25%, and classed timeouts at 10%.
- [ ] **E3. Hang injection.**
  - Add `--hang p,ms` to every CardioSys: a UI-thread stall of 2 s and of 8 s, either side of the 5 s "not responding" threshold.
  - Detect it with `IsHungAppWindow` ([MS Learn](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-ishungappwindow)).
  - **Pass:** no action is sent into a hung window, and the step resumes after the stall.
- [ ] **E4. Memory cap.** Apply `JOBOBJECT_EXTENDED_LIMIT_INFORMATION` to the target, then kill it mid-step (`TerminateProcess`). **Pass:** a crash is reported as a crash, and the next row relaunches.
- [ ] **E5. RTL builds.**
  - Build RTL variants: `WS_EX_LAYOUTRTL` for Win32, `FlowDirection=RightToLeft` for WPF, `dir=rtl` for Electron, `setLayoutDirection` for Qt. Use localized strings. No OS change is needed.
  - **Pass:** S-pass. Coordinate-offset clicks (Pascal) must mirror.
- [ ] **E6. Focus stealing and topmost interlopers.** A chaos helper process calls `SetForegroundWindow` and raises topmost windows. **Pass:** `winrpa_click_covered` fires, and the step recovers.
- [ ] **E7. Huge or slow UIA provider fixture.** Build a custom provider from the Fragment Provider sample ([MS Learn](https://learn.microsoft.com/en-us/windows/win32/winauto/samples-entry)) that sleeps N ms per call, with a 20-level tree. **Metric:** time-to-find with and without CacheRequest.
- [ ] **E8. Lock screen, secure desktop and session state.** Test `rpa_is_interactive_desktop()` and `rpa_session_check()` against `LockWorkStation`, which only the user can reverse (**needs approval**). **Pass:** X-pass.
- [ ] **E9. Theme and contrast.** Dark mode, high contrast and text scaling are system settings that **need approval** and a revert script. **Pass:** S-pass for UIA builds, F-pass for pixel builds.
- [ ] **E10. Foreign fixtures.**
  - Run winrpa's primitives against FlaUI's WinForms and WPF test apps (MIT, built from source; the git clone **needs approval**) ([FlaUI](https://github.com/FlaUI/FlaUI/tree/master/src/TestApplications)).
  - Avoid pywinauto's prebuilt binaries, whose provenance is unknown ([pywinauto apps](https://github.com/pywinauto/pywinauto/tree/atspi/apps)).

### Metrics to report for every build × condition

| Metric | Definition | Why |
|---|---|---|
| Row pass rate with Wilson 95% CI | ok ÷ found rows | Makes "how many runs" explicit |
| Flake rate | Share of seeds that both pass and fail across N identical reruns | Async-wait causes dominate UI flakiness, 52% on web ([Romano et al.](https://arxiv.org/abs/2103.02669)) |
| **Silent wrong outcomes** | Rows where the runner's belief disagrees with the event log or PDF | The dangerous class in clinical use. Report it separately from loud failures |
| Recovery rate | Injected interruptions handled without aborting the row | The chaos knob's real target |
| p50/p95 seconds per step and per row | From `steps.csv` | Catches slow providers, like VCL's 5× |
| Wake-up / realize / OCR latency | Per capability | Needed to tune timeouts |
| Diagnostic completeness | Share of failures with a tree, screenshot and OCR dump | 100% is a proposed gate |
| Access path used | uia / cdp / jab / ocr / textbuffer per step | Shows silent fallback drift |
| Fault-detection yield | New winrpa bugs per 1,000 rows, classified by Romano's root-cause groups | Audits coverage |

## Dependency table

Status uses three values: "Installed today" (2026-12-12, user-approved), "Already present" (confirmed by local probe or the brief), and **"Needs approval"**, which marks anything not yet on the machine. NuGet restores are pre-approved. Every other download needs a yes. "Admin/setting" flags an install that needs elevation, or a change to a system or user setting.

| Item | Used by tasks | Status | Size | Licence | Admin / setting |
|---|---|---|---|---|---|
| Rust 1.100.1 + cargo + tauri-cli 2.11.4 (`C:\Users\lauye\.cargo\bin`) | 20 | Installed today | Not captured. Sources conflict: about 2 GB minimum vs a 9 GB rustup cache ([rust-pc](https://rust-pc.github.io/install-rust-on-windows.html); [Rust forum](https://users.rust-lang.org/t/installing-microsoft-c-build-tools/133170)) | Not captured | No |
| Go 1.27.5 (`C:\Users\lauye\winrpa-tools\go\bin\go.exe`) | 21 | Installed today | Not captured | Not captured | No |
| Python 3.12 venv `pygui`: PySide6 6.12.1 (+ Addons, WebEngine, Pdf) | 7 | Installed today | Essentials wheel 81.9 MB; addons not captured | LGPL-3.0 / GPL / commercial ([PyPI](https://pypi.org/project/PySide6-Essentials/)) | No |
| wxPython 4.3.2 (venv) | 11 | Installed today | 19.7 MB (cp314 wheel) | LGPL-2.0+ with wxWindows exception ([PyPI](https://pypi.org/project/wxPython/)) | No |
| Dear PyGui 2.3.1 (venv) | 2 | Installed today | about 1.9 MB | MIT ([PyPI](https://pypi.org/project/dearpygui/)) | No |
| Textual 8.2.8, CustomTkinter 6.0.0 (venv, local probe) | 11, 12 | Installed today | Not captured | Not captured | No |
| CMake 4.3.1 (bundled with VS 18) | optional (Flutter runner, ImGui) | Installed today / present | Bundled | Bundled with VS | No |
| .NET SDK 8/10 + maui-windows workload; MAUI 10.0.20 packs offline | 1, 4, 9, 15–19 | Already present | Installed | MIT | No |
| VS 18 Community: MSVC 14.51, NativeDesktop, ManagedDesktop, Universal (UWP), ATL | 5, 8, 10, 17 | Already present | Installed | VS Community terms (organisational limits) | No |
| Windows SDK 10.0.26100 (makeappx); NETFX 4.8 Tools (AxImp, TlbImp; local probe) | 8, 17 | Already present | Installed | Microsoft | No |
| .NET Framework 4.8.1+ runtime; v4.8 targeting pack; legacy csc (C# 5) | 1, 6, 8, 9 | Already present (no 4.8.1 targeting pack) | Installed | Microsoft | No |
| Windows App Runtime 1.1, 1.4–1.8, 2; Developer Mode on | 15, 17, 19 | Already present | Installed | Microsoft | Developer Mode already set |
| JDK 25 Temurin (`jabswitch`, `jaccessinspector`, `jaccesswalker`, `windowsaccessbridge-64.dll`, `jpackage`; local probe) | 3, 22 | Already present (not on PATH) | Installed | GPLv2 + CE (Temurin) | `jabswitch -enable` changes a per-user accessibility setting: **ask** |
| Python 3.14 (Tk 9.0.4) and 3.12 (Tk 8.6.15) | 11 | Already present | Installed | PSF | No |
| Node 25, Electron build | 14, 21 | Already present | Installed | MIT | No |
| Flutter 3.47.2 | 10 | Already present | Installed | BSD | No |
| Excel M365 16.0.20625 | 13 | Already present | Installed | M365 | VBA object-model trust is a security setting: **ask** |
| `mshta.exe`, `msvbvm60.dll`, Windows Terminal 1.25, WSL, mstsc, `Windows.Media.Ocr` | 2, 6, 12, 24, 27 | Already present | In OS | Microsoft | Changing the default terminal is a user setting: **ask** |
| NuGet: `Microsoft.WindowsAppSDK`, WinUI templates (0.0.5-alpha), `Microsoft.Windows.SDK.BuildTools.WinApp`, Win2D | 15, 19 | Pre-approved restore | "Several hundred MB" (unsourced) | Microsoft | No |
| NuGet: UWP .NET 9/10 packages | 17 | Pre-approved restore | Not captured | Microsoft | No |
| NuGet: Avalonia.Templates, Avalonia.Controls.DataGrid, Uno.Templates, uno.check | 18 | Pre-approved restore | Not captured | Open-source cores; paid add-ons not needed ([Avalonia](https://avaloniaui.net/blog/retiring-accelerate)) | No |
| NuGet: CefSharp.WinForms, CefSharp.Wpf.NETCore | 16 | Pre-approved restore | about 100–200 MB (unsourced) | BSD (CefSharp) | No |
| NuGet: `Microsoft.NETFramework.ReferenceAssemblies(.net481)` | 1 | Pre-approved restore | Small | Microsoft | No |
| WinApp CLI (`winget install Microsoft.winappcli`) | 15 (optional) | **Needs approval** | Not captured | Not verified | No |
| `Microsoft.VisualStudio.Component.VC.ATLMFC` | 23 | **Needs approval** | Not found | VS Community terms | **Admin** (VS Installer modify) |
| OpenJFX SDK (JavaFX 27 docs linked) | 22 | **Needs approval** | Not sourced | GPL + Classpath exception ([openjfx.io](https://openjfx.io/)) | No |
| Microsoft 365 Access Runtime | 25 | **Needs approval** | Not found | Free, redistributable ([Microsoft](https://www.microsoft.com/en-us/download/details.aspx?id=50040)) | **Admin**. Coexistence with C2R unverified |
| twinBASIC Community Edition | 24 | **Needs approval** | Not captured | Free, commercial use allowed; moving to subscription ([nolongerset](https://nolongerset.com/twinbasic-update-january-6-2026/)) | No |
| .NET Framework 4.8.1 Developer Pack (alternative to the NuGet) | 1 | **Needs approval** | Not checked | Microsoft | **Admin** |
| Tesseract 5.5.x (UB Mannheim) or the R `tesseract` package | 2, 27–29 | **Needs approval** (`Windows.Media.Ocr` is the zero-install default) | Not captured | Apache-2.0 | Admin if installed to Program Files *(inference)* |
| crates.io crates for Tauri | 20 | **Needs approval** (network fetch) | Not captured | Mixed MIT/Apache | No |
| Wails v3 CLI (`go install …wails3@v3.0.0`) + Go modules | 21 | **Needs approval** | Not captured | MIT *(not sourced)* | No |
| Neutralinojs `neu` CLI (npm -g) + runtime binaries | 21 | **Needs approval** | Not captured | MIT *(not sourced)* | No |
| pub.dev: `file_selector`, `pdf` (optional) | 10 | **Needs approval** | Small | BSD/Apache *(not sourced)* | No |
| PyInstaller or Nuitka (optional freezing), Kivy | 7, 26 | **Needs approval** | Not captured | GPL+exception / Apache / MIT *(not sourced)* | No |
| Dear ImGui source (git clone; optional C++ twin of task 2) | 2 | **Needs approval** | Small | MIT | No |
| MSYS2 + `mingw-w64-ucrt-x86_64-gtk4` 4.22.4-1 + PyGObject | 31 | **Needs approval** | Several hundred MB to more than 1 GB (unsourced) | GPL/LGPL | Installer location may need admin *(inference)* |
| xrdp + Xfce in WSL Ubuntu | 27 | **Needs approval** | Not captured | Apache-2.0 (xrdp) | sudo in WSL; opens a local port (bind to 127.0.0.1) |
| TigerVNC server (WSL) + viewer (Windows), noVNC/websockify | 28 | **Needs approval** | Not captured | GPL (TigerVNC) | Local ports, loopback only |
| Docker Engine in WSL + `guacamole/guacamole`, `guacamole/guacd` 1.6.0 | 28 | **Needs approval** | Large (not captured) | Apache-2.0 | sudo in WSL |
| VirtualBox 7.2 (base only) | 29 | **Needs approval** | Not captured | GPLv3. Skip the PUEL Extension Pack | **Admin**; installs drivers and network adapters |
| Windows 11 Enterprise 90-day evaluation ISO | 29 | **Needs approval** | about 5.8 GB (23H2 figure) | Evaluation licence; registration | VM only |
| TK4- MVS 3.8j + wc3270 / s3270 / ws3270 | 30 | **Needs approval** | about 500 MB unzipped; x3270 not captured | TK4- unconfirmed; x3270 believed BSD-style (unconfirmed) | Local port 3270 |
| FlaUI test apps (git clone, build from source) | E10 | **Needs approval** | Small | MIT | No |
| Elevated CardioSys runs | 5 | No install | | | **UAC prompt the user must approve each launch** |
| DPI scale, high contrast, dark mode, text scale, lock screen, Edge IE-mode setting, HKLM WebView2 policy | E1, E8, E9, 6, 20 | No install | | | **System or user setting changes: ask, with a revert script**. HKLM needs admin |

## Conflicts, inferences and what remains unknown

Several sources disagree, and the task list is built to settle these by measurement rather than assume an answer.

The **OCR engine choice** hangs on an unresolved claim. A search summary said `Windows.Media.Ocr` needs package identity, but the fetched OcrEngine page does not say so ([MS Learn](https://learn.microsoft.com/uwp/api/windows.media.ocr.ocrengine)). Task 2 should test it from `Rscript.exe` before committing to the zero-install engine.

The **UIAccess integrity level** is contested. Microsoft says a non-admin UIAccess process gets only "medium+" ([MS Learn](https://learn.microsoft.com/windows/win32/winauto/uiauto-securityoverview)), while Project Zero describes High IL under Administrator Protection ([Project Zero](https://projectzero.google/2026/02/windows-administrator-protection.html)). This does not change task 5, because UIAccess is impractical for an R package either way.

Minor conflicts remain on several points:

- whether self-contained unpackaged WinUI 3 can use `PublishSingleFile` ([MS Learn](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/self-contained-deploy/deploy-self-contained-apps));
- Wails' minimum Go version (1.26 versus older docs' 1.25);
- Flutter's output path;
- Rust's disk footprint;
- VBScript's removal date. Microsoft's blog says phase 2 is around 2027, and Neowin reports it could come earlier ([Neowin](https://www.neowin.net/news/microsoft-may-disable-vbscript-early-in-windows-11-24h2-25h2-shares-detailed-official-guide/)).

The remote-delivery notes say winrpa has "neither" an in-session agent nor an image fallback. The package in fact exports `rpa_find_image`, `rpa_click_image` and `rpa_wait_image`. The real gap is OCR text-finding and readback.

Several expectations in the coverage map are inferences that the prototypes exist to test:

- the WebView2-style PID chain in Qt WebEngine;
- conhost versus Windows Terminal PID ownership;
- MSForms and Access windowlessness;
- Tk child HWNDs accepting PostMessage;
- FileSavePicker running out of process;
- whether Tauri release builds honour an injected CDP port.

The earlier survey's prediction that the click guard would refuse WebView2 clicks was confirmed and fixed as REPORT item 10. That is encouraging evidence that code-reading inferences like these are worth testing first. No source gave market share for any of these toolkits in hospital software. The relevance ordering therefore remains a qualitative synthesis from the earlier clinical-platform research.

## Conclusion

The suite so far tested how many toolkits winrpa can read. The next phase should test **what winrpa does when it cannot read**. The six passing builds share a hidden assumption: a semantic channel always exists, and the app's PID owns the window. Nearly every uncovered form breaks one of those two assumptions, through missing semantics, a different channel, or a different owning process. Measuring winrpa only by how many toolkits pass will therefore understate the risk. The more telling numbers are the **silent-wrong-outcome count** and the **access-path drift** per step. A robot that quietly fails over from UIA to OCR, or clicks a recycled grid row, is more dangerous in a clinical workflow than one that stops.

Three choices give that phase its leverage. The first is that the cheapest invisible target, Dear PyGui (installed today), is also the bench for the capability that matters most commercially: OCR readback for Citrix and RDP. The second is that most of what remains, including WinUI 3, CefSharp, UWP, Avalonia and MAUI, sits behind a NuGet restore the user has already approved. The third is that the expensive Tier 3 items, VMs and remote servers, are only worth building once tasks 0, 2 and 5 have given winrpa a fallback engine and fail-fast diagnostics to test with.
