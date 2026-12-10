# Cross-platform and scripting UI toolkits: how they expose controls to UI Automation on Windows (state as of late 2026)

Scope: Windows only. winrpa finds elements by Name, AutomationId, ClassName and ControlType, uses the Invoke, Value and Selection patterns, and falls back to raw SendInput. It has been tested against Electron, Win32, Lazarus LCL and Delphi VCL. Each section below gives cited findings first, then inferences, which are marked as such. Older sources are flagged with their year.

---

## Q1. Which toolkits are effectively invisible to UIA by default, and does winrpa need a fallback (image matching, OCR, keyboard only)?

### Takeaway
Six toolkits show winrpa little or nothing by default:
- Java Swing/AWT without Java Access Bridge (JAB)
- Compose Multiplatform Desktop on Windows, which depends on JAB
- GTK 3
- GTK 4 before 4.18
- Dear ImGui / Dear PyGui
- Tkinter/CustomTkinter on Tk 8.6

Several others expose a provider that is lazy or partial:
- Flutter: built on demand, and MSAA-first
- egui: lazy AccessKit
- wxWidgets: native controls are fine, but generic custom-drawn controls are weak
- Tk 9.1: MSAA only

These are well covered: Qt (native UIA since 5.11), Avalonia 11, Uno 6.6 on Skia/Win32, JavaFX (native UIA), and AccessKit-based toolkits (Slint, egui, GTK 4.18+). winrpa does need a non-UIA fallback: keyboard-only driving plus image/OCR, and ideally a JAB backend for Java.

### Cited findings

**Per-toolkit status**

- **Qt (Widgets and Quick):**
  - Qt supports UI Automation on Windows. The MSAA backend was replaced with UIA in Qt 5.11 with no application changes required. — [Qt accessibility docs (Qt 6)](https://doc.qt.io/qt-6.2/accessible.html); [qtbase uiautomation plugin log](https://code.qt.io/cgit/qt/qtbase.git/log/src/plugins/platforms/windows/uiautomation)
  - Qt implements accessibility for its own widgets and recommends using Qt widgets where possible. Custom widgets need their own QAccessibleInterface. — [Qt Widgets accessibility](https://doc.qt.io/QT-6/accessible-qwidget.html)

- **Avalonia 11:**
  - The platform table lists "UI Automation (UIA)" on Windows with "Full support".
  - "Most built-in controls create their automation peers automatically". Custom controls may need an `OnCreateAutomationPeer` override.
  - Source: [Avalonia accessibility docs](https://docs.avaloniaui.net/docs/app-development/accessibility)

- **Uno Platform:**
  - Uno 6.6 (2026) announced screen-reader support for Skia-rendered apps on Windows, macOS and WebAssembly.
  - The Uno docs say Win32/Skia peers appear as UIA provider nodes that Narrator queries directly, and the tree is active without a manual step. (On WASM, a Tab press is needed first.)
  - Sources: [Uno accessibility overview](https://platform.uno/docs/articles/features/accessibility/index.html); [Uno automation peers](https://platform.uno/docs/articles/features/accessibility/automation-peers.html); [InfoQ on Uno 6.6, Aug 2026](https://infoq.com/news/2026/08/uno-platform-6-6)
  - AutomationProperties (Name, AutomationId, HelpText, LiveSetting and others) map to their UIA equivalents on Win32. — [Uno AutomationProperties reference](https://platform.uno/docs/articles/features/accessibility/automation-properties.html)
  - Conflict: the docs mark Linux as supported, while the 6.6 announcement lists Linux as "planned". This does not affect Windows.

- **GTK 3:**
  - A GNOME forum answer says GTK 3 has no support for accessibility APIs on Windows or macOS, "never had, and won't get it", because the toolkit is frozen. — [GNOME Discourse](https://discourse.gnome.org/t/question-gtk3-and-gtk4-how-broken-is-accessibility-on-non-linux-platforms/5981)
  - An old GNOME bug "GTK+ on win32 does not support MSAA" is marked obsolete. — [GNOME bugzilla 303304](https://bugzilla.gnome.org/show_bug.cgi?id=303304)

- **GTK 4:**
  - Before 4.18 there was no Windows accessibility.
  - GTK 4.18 merged an AccessKit backend: "for the very first time, GTK applications can be accessible on Windows and macOS". Linux still defaults to AT-SPI.
  - Sources: [GNOME Discourse "An accessibility update"](https://discourse.gnome.org/t/an-accessibility-update/28809); [GTK blog, accessibility tag](https://blog.gtk.org/tag/accessibility/)
  - AccessKit's Windows adapter (`accesskit_windows`) implements UI Automation. — [AccessKit GitHub](https://github.com/AccessKit/accesskit)

- **AccessKit-based toolkits (egui, Slint):**
  - AccessKit is "accessibility infrastructure for toolkits that render their own user interface elements". — [AccessKit GitHub](https://github.com/AccessKit/accesskit)
  - egui: AccessKit is enabled by default in eframe on native platforms. It is lazy: a context only starts generating AccessKit trees once the integration enables AccessKit. The egui PR deferred initialization until a screen reader requests information. — [egui accessibility.md](https://raw.githubusercontent.com/emilk/egui/main/docs/accessibility.md); [egui PR #2294](https://github-redirect.dependabot.com/emilk/egui/pull/2294)
  - Slint's winit backend contains an AccessKit bridge, which maps AccessKit actions to Slint accessibility actions. This is from source code, not docs; completeness on Windows is unverified. — [i-slint-backend-winit 1.9.2 accesskit.rs](https://docs.rs/crate/i-slint-backend-winit/1.9.2/source/accesskit.rs); historical request [Slint issue #32](https://github.com/slint-ui/slint/issues/32)
  - AccessKit's Windows adapter "doesn't yet support all possible widget types". — [AccessKit crate docs](https://docs.rs/crate/accesskit/latest)

- **wxWidgets:**
  - wxAccessible wraps MSAA IAccessible. On WM_GETOBJECT, wxWidgets passes back the wxAccessible for the window, and custom windows must supply their own. — [wxWidgets accessibility tutorial](https://wxwidgets.org/docs/tutorials/accessibility/); [wxAccessible docs, 2.6 era (old)](https://wxd.sourceforge.net/wxWidgets-2.6.4/docs/html/wx/wx_wxaccessible.html)
  - wxGrid is drawn by wxWidgets, not native. It only got "basic accessibility support" in 2024 (PR #24368). — [wxWidgets blog "great grid upgrades", Jun 2024](https://wxwidgets.org/blog/2024/06/great-grid-upgrades); [PR #24368](https://www.github.com/wxWidgets/wxWidgets/pull/24368)
  - A user reports that wxTreeListCtrl, built on generic wxDataViewCtrl, did not work with Narrator at all. — [wxWidgets forum](https://forums.wxwidgets.org/viewtopic.php?p=197247)
  - wxRichTextCtrl is reported inaccessible to screen readers (issue #26051). — [wx-dev](https://groups.google.com/g/wx-dev/c/fg-oQMZ0QCk)

- **Tk / Tkinter:**
  - TIP 733 (Kevin Walzer, 2025) adds out-of-the-box accessibility to Tk 9.1. The Windows file `tkWinAccessibility.c` implements MSAA. The author said he did not want to "reinvent the wheel" with a full UIA implementation for Narrator. — [tcl-core mailing list](https://sourceforge.net/p/tcl/mailman/message/59245775); [Tk source](https://core.tcl-lang.org/tk/info/f5796a3e45c5a9c865c444411af082feef8b05af7452b2be0fe7f5bb6c57d183)
  - Debian's Tk 9.1 (experimental) ships a `tk accessible` command that "adds screenreader support for core Tk and ttk widgets". — [Debian manpage accessible.3tk](https://dyn.manpages.debian.org/experimental/tk9.1-doc/accessible.3tk.en.html)

- **Dear ImGui:**
  - ImGui-made UI "is not discoverable by screen readers". Accessibility is tracked in ImGui issue #4122, and suggested routes are AccessKit or Tolk. — [vvvv forum](https://forum.vvvv.org/t/making-screen-reader-accessible-ui/22777)
  - A 2025 discussion found no immediate-mode GUI with screen-reader support. — [Ziggit "Accessible immediate-mode GUIs"](https://ziggit.dev/t/accessible-immediate-mode-guis/12210)

- **Windows console (conhost and Windows Terminal):**
  - The two share a UIA provider for the terminal area, introduced in 2019. — [Windows Terminal a11y 2023 doc (mirror)](https://cdn05042023.gitlink.org.cn/folkslinux/windows-terminal/src/branch/main/doc/terminal-a11y-2023.md)
  - Windows Terminal raises cursor, output and selection events. ConHost raises only text-changed events. — same doc
  - A proposed VT sequence would let CLI apps control screen-reader announcements, because TUIs cause the entire prompt to be re-read. — [microsoft/terminal #13666](https://github.com/microsoft/terminal/issues/13666)

- **Java Swing, Compose Desktop, JavaFX, Flutter:** see Q2 and Q3.

### Inferences

**Tier list for winrpa testing priority**

1. **Invisible without help.** Each needs a non-UIA backend or fallback:
   - Swing/AWT and Compose Desktop. You get one opaque top-level window unless JAB is on, and even then UIA does not see it; you need a JAB client (see Q3).
   - GTK 3.
   - Dear ImGui / Dear PyGui.
   - Tk 8.6, which covers most Tkinter in the wild today.
   - CustomTkinter. It draws widgets on Tk canvases, so even Tk 9.1's MSAA support for core and ttk widgets is unlikely to cover it. This is unverified, and no source was found.

2. **Lazy or partial.** winrpa must "poke" these and retry:
   - Flutter: MSAA only by default, with the tree built after the first WM_GETOBJECT.
   - egui: lazy AccessKit tree.
   - GTK 4.18+ and Slint: AccessKit is new and its coverage is incomplete.
   - wxWidgets: generic controls such as wxGrid, wxDataViewCtrl and wxRichTextCtrl.
   - Tk 9.1: MSAA via the UIA proxy, so expect a thin Name/Role mapping and no AutomationId.

3. **Good.** Qt Widgets, Qt Quick with Accessible properties, Avalonia 11, Uno 6.6 Skia, JavaFX, and wxWidgets native controls (real Win32 HWNDs, much like raw Win32).

**HWND structure (inferred)**
- Toolkits that render themselves use one HWND per top-level window, so FindWindow/ClassName per control will not work. These include Flutter, Avalonia, Uno Skia, Compose (via a Swing/AWT host), Slint, egui, ImGui, GTK, Qt Widgets in default "alien" mode, and Qt Quick.
- Only wxWidgets and Tk (partially) create real child HWNDs per control.
- This matches the Delphi TStringGrid/TSpeedButton failure mode winrpa already knows: any element without a provider collapses into its host window.

**Fallbacks winrpa should have**
- (a) Keyboard-only navigation: Tab, accelerators, typing into the focused control. It works for every toolkit, including ImGui.
- (b) Window-relative coordinate clicks with screenshot verification.
- (c) Template matching or OCR for labels and grids.
- (d) For Java, a separate JAB backend, as UiPath, Power Automate and Hyland RPA all ship one.
- (e) For TUIs, read text through the UIA TextPattern on the console/Terminal window and drive it with keystrokes.

**TUI apps (Textual, Ratatui)**
- These are cell grids written via VT sequences. UIA exposes only the terminal's text buffer, not widgets.
- Automation means reading the text buffer through TextPattern or the clipboard, plus SendInput keystrokes. There will never be element-level Name or AutomationId.
- Under Windows Terminal, the HWND is a XAML-island host window, not the conhost window. This is from experience, not from a source.

**Common dialogs (mostly inferred)**
- Qt QFileDialog uses the native Windows IFileDialog by default unless `DontUseNativeDialog` is set, and QMessageBox is Qt-drawn. I did not find a fetched source for this.
- Avalonia's StorageProvider uses the native Win32 file dialog. Unverified.
- Flutter has no built-in dialog; plugins such as file_selector call native IFileDialog. Unverified.
- Swing JFileChooser and JOptionPane are Java-drawn, so they are invisible to UIA without JAB. JavaFX FileChooser uses the native OS dialog. Both unverified in this pass.
- GTK on Windows can use native dialogs (GtkFileChooserNative). Unverified.
- Tk `tk_getSaveFile` and `tk_messageBox` use native Win32 common dialogs on Windows. Unverified, but this matches long-standing Tk behaviour.
- Practical rule: the Save/Open dialog is usually a native #32770 or IFileDialog that winrpa already handles, even when the main app is invisible. Message boxes are frequently toolkit-drawn.

### Gaps
- No primary source confirming how each toolkit shows message boxes and Save dialogs on Windows. The dialog bullets above are inferred from general knowledge and should be checked against each toolkit's API docs (QFileDialog::Option, Avalonia IStorageProvider, JavaFX FileChooser, GtkFileChooserNative, tk_getSaveFile).
- Slint's official Windows accessibility status and widget coverage were not confirmed from Slint docs. Only a source-code bridge was found.
- Dear PyGui accessibility: no source found at all. It wraps Dear ImGui, so it is presumably equivalent (none), but this is unconfirmed.
- No source on whether CustomTkinter widgets participate in Tk 9.1 accessibility.
- No measured data on how UIA clients (Inspect, FlaUI, pywinauto UIA backend) see GTK 4.18 AccessKit or Slint trees in practice.

---

## Q2. Flutter on Windows: does the semantics/accessibility tree only build when a screen reader is active, and how do UIA clients trigger it?

### Takeaway
Flutter builds no semantics tree until something asks for an accessibility object. Any WM_GETOBJECT with `OBJID_CLIENT` (MSAA) or `UiaRootObjectId` (UIA) turns semantics on. The native UIA root provider is compiled out by default (`FLUTTER_ENGINE_USE_UIA`), so UIA clients see Flutter through the MSAA/IAccessibleEx proxy. A UIA client therefore "wakes" Flutter just by querying the window. Expect the first query to return an empty or partial tree, and plan to re-query.

### Cited findings
- **The trigger.** The engine source says "On Windows, we don't get a notification that the screen reader has been enabled or disabled... Instead, we enable semantics in Flutter if Windows issues queries for Microsoft Active Accessibility (MSAA) COM objects." `OnGetObject` calls `OnUpdateSemanticsEnabled(true)` when the request is either `UiaRootObjectId` or `OBJID_CLIENT`. — [flutter_window.cc (Windows embedder source)](https://api.flutter.dev/windows-embedder/flutter__window_8cc_source.html)
- **UIA is off by default.** The UIA return path (`UiaReturnRawElementProvider`) is inside `#ifdef FLUTTER_ENGINE_USE_UIA`, with the comment "TODO(schectman): UIA is currently disabled by default" (issue 114547). The MSAA path (`LresultFromObject(IID_IAccessible, ...)`) is not gated. — [flutter_window.cc](https://api.flutter.dev/windows-embedder/flutter__window_8cc_source.html); [Accessibility on Windows (engine docs)](https://flutter.googlesource.com/mirrors/flutter/+/HEAD/docs/platforms/desktop/windows/Accessibility-on-Windows.md)
- **What the accessibility node implements.** `AXPlatformNodeWin` implements MSAA IAccessible plus IAccessibleEx, which exposes UIA properties through MSAA. One example is "to get `AutomationId` accessibility property from Flutter `SemanticsNode::identifier`". — [Accessibility on Windows (engine docs)](https://flutter.googlesource.com/mirrors/flutter/+/HEAD/docs/platforms/desktop/windows/Accessibility-on-Windows.md)
- **The fragment root.** It generally maps one-to-one to a window. The view is created with `CreateWindowEx(0, ...)` as `WS_CHILD | WS_VISIBLE`, initially parented to `HWND_MESSAGE`. — [engine docs](https://flutter.googlesource.com/mirrors/flutter/+/HEAD/docs/platforms/desktop/windows/Accessibility-on-Windows.md); [flutter_window.cc](https://api.flutter.dev/windows-embedder/flutter__window_8cc_source.html)
- **Unit tests** call `OnUpdateSemanticsEnabled(true)`, send `WM_GETOBJECT`, and check that the result supports IAccessible. In IAccessible mode, it should not support IAccessibleEx. — [Flutter Windows embedder unit tests](https://api.flutter.dev/windows-embedder/flutter__windows__unittests_8cc_source.html)
- **A past crash.** WM_GETOBJECT arriving before the view was attached caused a crash, fixed in engine PR #43368. — [flutter engine PR #43368](https://github.com/flutter-team-archive/engine/pull/43368)
- **Platform comparison.** Linux enables semantics at startup and macOS starts them off; Windows enables them on query. — [flutter/flutter #196280](https://github.com/flutter/flutter/issues/196280)

### Inferences
- **How winrpa wakes Flutter.** Any `IUIAutomation::ElementFromHandle` on the Flutter window makes the UIA MSAA proxy send WM_GETOBJECT/OBJID_CLIENT, which enables semantics. Semantics are then produced asynchronously by the Dart framework on the next frame. winrpa should:
  - (1) touch the window once;
  - (2) wait about 100–500 ms, or until the child count is above 0;
  - (3) re-walk the tree.
  No screen reader or `SPI_SETSCREENREADER` is needed. Timing is not sourced; measure it.
- **AutomationId.** It only appears when the developer set `Semantics(identifier: ...)`. Otherwise it will be empty.
- **Names.** These come from semantics labels, so controls with text labels get a Name automatically, but icon-only buttons often do not.
- **Patterns.** Because the bridge is MSAA plus IAccessibleEx, expect the LegacyIAccessible pattern and the default action rather than rich Invoke/Value/Selection patterns. Use `DoDefaultAction` as the Invoke fallback.
- **Structure.** The whole Flutter UI is one child HWND inside the runner's top-level window. Per-control HWND lookup will not work. Real Flutter Windows apps use class names such as "FLUTTER_RUNNER_WIN32_WINDOW" and "FLUTTERVIEW"; this is from general knowledge, not a fetched source.
- **Testing route.** Flutter's own `integration_test`/`flutter_driver` runs in-process and needs the app built with test hooks, so it is unavailable against a shipped binary. External RPA must go through the MSAA path above.

### Gaps
- No current (2026) confirmation of whether `FLUTTER_ENGINE_USE_UIA` has been turned on by default in recent stable releases. The TODO and issue #114547 were the latest evidence found. Check `flutter_window.cc` in the current stable engine.
- No measured data on how long after first WM_GETOBJECT the tree becomes populated.
- No source on UiPath or Power Automate Desktop specifically handling Flutter Windows apps.

---

## Q3. Java Swing / JavaFX: what does UIA see without Java Access Bridge, and how do RPA tools handle Java apps?

### Takeaway
Swing/AWT accessibility (JAAPI) is reachable on Windows only through Java Access Bridge, a separate, non-UIA API that is off by default. A pure UIA tool sees each Swing frame as one opaque `SunAwtFrame` window. JavaFX is different: it implements the OS accessibility API (UIA) natively and does not use JAB. Commercial RPA tools handle Swing with their own in-JVM agents or JAB clients, not UIA. winrpa needs either a JAB backend (WindowsAccessBridge-64.dll) or a keyboard/image fallback for Swing-based hospital systems.

### Cited findings
- **Swing and JAAPI.** JAAPI support is built into Swing components. JAB is the Windows bridge that exposes it to assistive technology. — [Oracle: Enabling and Testing JAB (Java 22)](https://docs.Oracle.com/en/java/javase/22/access/enabling-and-testing-java-access-bridge.html)
- **JAB is off by default.**
  - It is enabled with `jabswitch -enable` or the Control Panel. jabswitch writes `.accessibility.properties` in the user's home directory.
  - "To have any effect, the assistive technology must support the Java Access Bridge", meaning a generic UIA client does not benefit.
  - You cannot disable JAB through the Ease of Access Center.
  - Sources: [jabswitch man page](https://docs.oracle.com/en/java/javase/24/docs/specs/man/jabswitch.html); [Oracle JAB docs (Java 22)](https://docs.Oracle.com/en/java/javase/22/access/enabling-and-testing-java-access-bridge.html)
- **Restart required.** After enabling, you must restart the assistive technology and the Java applications. — [Oracle JAB overview](https://docs.oracle.com/en/java/javase/22/access/java-access-bridge-overview.html)
- **JDK test tools.** `jaccessinspector` and `jaccesswalker` ship with the JDK for testing JAB. — [Oracle JAB docs (Java 26)](https://docs.oracle.com/en/java/javase/26/access/enabling-testing-java-access-bridge.html); [jaccessinspector](https://docs.oracle.com/en/java/javase/11/tools/jaccessinspector.html)
- **JavaFX.** JEP 204, delivered in 8u40, says "JavaFX will implement the standard operating-system API so no special shared library such as the Java Access Bridge is required." A 2023 openjfx-dev reply confirms "JavaFX does not use AccessBridge" and supports Narrator on Windows. — [JEP 204](https://openjdk.org/jeps/204); [openjfx-dev 2023-03](https://mail.openjdk.org/pipermail/openjfx-dev/2023-March/039067.html)
- **JavaFX was UIA-only.** JAWS failed with JavaFX because it asked for MSAA, which JavaFX did not answer; the bug is marked fixed. JAB inspection tools show no scene graph for JavaFX apps. — [JDK-8096572](https://bugs.openjdk.org/browse/JDK-8096572); [openjfx-dev thread 2023](https://mail.openjdk.org/pipermail/openjfx-dev/2023-March/039066.html)
- **UiPath.**
  - The Java extension supports JREs from Java 3 to Java 24. Injection is the default mechanism, with extension installation as the backup. Java 9+ requires loading the bridge files from a custom folder because the extension mechanism is deprecated.
  - It covers only AWT apps (Swing, Oracle Forms, Fujitsu JBK). SWT apps are automated with Active Accessibility.
  - Diagnostic: "If the entire window is selected, it means that the extension is not working properly." Swing windows show class names like `SunAwtFrame`.
  - Source: [UiPath Extension for Java (2026.10)](https://docs.uipath.com/studio/standalone/2026.10/user-guide/extension-for-java)
- **Power Automate Desktop.**
  - Supports Java 7 and above, and applets on Java 7/8. OpenJ9 is not supported.
  - It installs its own Java files (PAD.Java.Installer.exe). For Java above 8 it loads an agent via the JVM Attach API or `-javaagent:PAD.JavaBridge.jar`.
  - Microsoft's troubleshooting says to *disable* "Enable Java Access Bridge" in Control Panel.
  - SWT apps have a `BlockSwt` setting.
  - Sources: [Power Automate: Java automation](https://learn.microsoft.com/en-us/power-automate/desktop-flows/how-to/java); [Can't access the elements of a Java application](https://learn.microsoft.com/en-us/troubleshoot/power-platform/power-automate/cannot-access-java-application-elements); [SWT support release plan](https://learn.microsoft.com/de-de/power-platform-release-plan/2022wave1/power-automate/java-automation-swt-framework-applications)
- **Other RPA vendors** (IA-Connect, Hyland RPA) instead require JAB to be enabled before the Java app starts. — [IA-Connect Java connector](https://learn.microsoft.com/en-us/connectors/iaconnectjava); [Hyland RPA: Enabling the JAB](https://support.hyland.com/r/Hyland-RPA/Installation-and-Update/Foundation-23.2/Hyland-RPA-Installation/Hyland-RPA-Designer-and-Activities-Installation/Enabling-the-Java-Access-Bridge)
- **Open-source JAB client.** `java-access-bridge-wrapper` (used by Robocorp/RPA Framework) is a Python wrapper over the Windows JAB DLL. — [PyPI java-access-bridge-wrapper](https://pypi.org/project/java-access-bridge-wrapper/0.9.7)
- **Compose Multiplatform Desktop.**
  - On Windows it is "Supported via Java Access Bridge", which must be enabled with `jabswitch.exe /enable`. Distributions must include the `jdk.accessibility` module.
  - A community report says it does not work with Narrator, only with JAWS and NVDA.
  - JetBrains issue #4779 calls the JAB enablement step "very inconvenient" for distributed apps.
  - Sources: [Kotlin docs: Compose desktop accessibility](https://kotlinlang.org/docs/multiplatform/compose-desktop-accessibility.html); [Kotlin Slack](https://slack-chats.kotlinlang.org/t/33300828/i-m-trying-to-get-accessibility-working-on-windows-jvm-but-i); [compose-multiplatform #4779](https://de.github.com/JetBrains/compose-multiplatform/issues/4779)

### Inferences
- **Without JAB, a Swing app in UIA** is a `SunAwtFrame` (or `SunAwtDialog`) window with essentially no meaningful children. JAB does not change that UIA view; it adds a parallel API that only JAB clients can see.
  - This is consistent with UiPath's "entire window selected" symptom and Oracle's "the AT must support JAB" caveat.
  - Swing is lightweight and draws everything inside that one heavyweight HWND.
- **For winrpa**, options in order of effort:
  - (a) keyboard-only plus image/OCR against the `SunAwtFrame`;
  - (b) a JAB backend: call `WindowsAccessBridge-64.dll` via a small C shim or via Python `java-access-bridge-wrapper` through reticulate. This requires `jabswitch -enable` and a Java app restart, which may be blocked on locked-down hospital machines;
  - (c) agent injection like UiPath and PAD, which is too invasive for an R package.
  - A 32-bit vs 64-bit bridge mismatch is a known pain point, so bundle the right DLL.
- **JavaFX** apps should be drivable by winrpa's existing UIA path. Name and patterns come from JavaFX's UIA provider. Whether AutomationId is mapped from the node `id` is unverified.
- **Oracle Forms** runs on the Java/AWT path per UiPath. It is common in older hospital ERP and lab systems and would be JAB-only.
- **Compose Desktop** behaves like Swing: one Skia canvas in an AWT window, with semantics exposed only via JAB.

### Gaps
- No primary source showing exactly what Inspect.exe or the FlaUI tree shows for a Swing frame with and without JAB. The "single opaque window" claim is inferred from the UiPath and Oracle statements above.
- Whether JavaFX maps `Node.id` to UIA AutomationId was not confirmed.
- No source on how SWT (Eclipse RCP) apps appear. UiPath and PAD say they use MSAA or a separate SWT path. SWT uses native Win32 controls, so it probably behaves like Win32, but this is unverified.

---

## Q4. Qt: is UIA native in Qt 6? Differences between Widgets and QML (C++ and PySide/PyQt)?

### Takeaway
Yes. Qt's Windows platform plugin has had a native UIA provider since 5.11, and it remains in Qt 6. The provider is part of the `qwindows` platform plugin, not a separate plugin to switch on.
- **Widgets:** standard widgets get UIA roles and patterns automatically.
- **Qt Quick/QML:** Qt Quick Controls get roles, but custom items and plain Text/Rectangle-based UIs need `Accessible.*` properties or show up as unnamed or missing nodes.
- **AutomationId:** Qt synthesizes it from the dot-joined objectName chain, so it is empty or truncated unless developers set objectName.
- PySide6/PyQt use the same C++ backend.

### Cited findings
- **Qt 6** supports UIA on Windows. The MSAA backend was replaced with UIA in Qt 5.11, internally and without app changes. — [Qt 6 accessibility](https://doc.qt.io/qt-6.2/accessible.html); [qtbase uiautomation source dir](https://code.qt.io/cgit/qt/qtbase.git/log/src/plugins/platforms/windows/uiautomation)
- **QML.** Accessibility metadata is added with the `Accessible` attached type, both for Qt-provided types and for custom C++ types. — [Qt Quick accessibility](https://doc.qt.io/QT-6/accessible-qtquick.html)
- **Widgets.** Qt implements accessibility for its own widgets, so "we recommend that you use Qt widgets where possible". — [Qt Widgets accessibility](https://doc.qt.io/QT-6/accessible-qwidget.html)
- **AutomationId.**
  - `QWindowsUiaMainProvider::automationIdForAccessible` builds the AutomationId from `objectName()` of the object and its parents, and stops at the first ancestor with an empty name.
  - For widgets, AutomationId is set via `QObject::setObjectName`.
  - A forum report says QML `objectName` likewise becomes the UIA AutomationId.
  - QWebEngineView content cannot get an AutomationId.
  - Sources: [qwindowsuiamainprovider.cpp](https://contribute.qt-project.org/doc/d9/db4/qwindowsuiamainprovider_8cpp_source.html); [QTBUG-99485](https://bugreports-test.qt.io/browse/QTBUG-99485); [Qt forum: Automation IDs in QML](https://forum.qt.io/post/814074)
- **Qt-specific limits.** There is no direct way to set AutomationId for QListView items; this is a 2021 mailing-list question. — [Qt Interest list 2021-05](https://lists.qt-project.org/pipermail/interest/2021-May/037073.html)
- **Known UIA bugs.**
  - QML static text that was read under 5.15 is not read by Narrator under Qt 6 (QTBUG-108272; resolution status unknown). — [QTBUG-108272](https://bugreports.qt.io/browse/QTBUG-108272)
  - QML and QtWidgets combo boxes lacked the UIA ExpandCollapse pattern (QTBUG-103591; fixed). — [QTBUG-103591](https://bugreports-test.qt.io/browse/QTBUG-103591)
- **Still evolving.** Proposals continue to add UIA properties such as PositionInSet/SizeOfSet on Windows (Dec 2025 to Aug 2026 threads). — [Qt development list, Dec 2025](https://lists.qt-project.org/pipermail/development/2025-December/046855.html); [Aug 2026 follow-up](https://lists.qt-project.org/pipermail/development/2026-August/047438.html)

### Inferences
- **What to switch on.** Nothing for the user. The UIA provider is compiled into `qwindows.dll` and activates on the first UIA query. The "accessibility plugin" concern in the brief applies mainly to custom widget accessibility plugins (`accessible/` plugin directory) and to Qt 4-era apps.
  - Apps deployed without the platform plugin's accessibility (a static or stripped build with `QT_NO_ACCESSIBILITY`, or `-no-feature-accessibility`) will be invisible. This is plausible for embedded or medical builds but unverified.
- **Qt Widgets** are "alien" (no HWND per widget) by default since Qt 4.4. ClassName lookups return Qt's own class names, such as `Qt5QWindowIcon` / `Qt6QWindowIcon` for top-level windows. These class names are from general knowledge, not a fetched source.
- **Custom-painted QWidgets** (paintEvent-only), QGraphicsView scenes and QOpenGLWidget/VTK render views are opaque unless the developer wrote a QAccessibleInterface. This is the Qt analogue of Delphi's TStringGrid problem and matters for imaging viewers.
- **QML apps** built from Rectangle plus MouseArea (common in custom-styled medical UIs) will expose almost nothing without `Accessible.role` and `Accessible.name`. Qt Quick Controls 2 are much better.
- **Squish (froglogic/Qt Group)** is the de facto Qt GUI test tool. It hooks into Qt's object model in-process, so it does not depend on UIA. No fetched source; general knowledge.
- **pywinauto/FlaUI** with the UIA backend generally work on Qt Widgets apps. No source was fetched for tool-specific behaviour.

### Gaps
- No fetched source confirming QFileDialog/QMessageBox native vs Qt-drawn behaviour on Windows in Qt 6.
- No fetched Squish documentation; Squish's mechanism is stated from general knowledge.
- Status of QTBUG-108272 (QML static text) in current Qt 6.x is unknown.

---

## Q5. Avalonia: state of its Windows UIA AutomationPeer support in 11.x

### Takeaway
Avalonia 11 uses a WPF/UWP-style AutomationPeer model and documents "full support" for UIA on Windows. Most built-in controls get peers automatically, AutomationProperties.Name and AutomationId are settable, and custom-drawn controls need their own peers. It is a good, likely-to-pass target for winrpa. The whole UI is one HWND rendered by Skia, so element lookup must go through UIA, not child windows.

### Cited findings
- **Peer model.** Each control has an `AutomationPeer` that describes its role, state and content to UIA on Windows. The model is "similar to WPF and UWP". Platform table: Windows UIA "Full support"; Browser "Partial". — [Avalonia accessibility docs](https://docs.avaloniaui.net/docs/app-development/accessibility)
- **AutomationId and Name.**
  - `AutomationProperties.AutomationId` is "a stable identifier for UI automation testing" and is not localized.
  - Name is "the most important accessibility property". Text-bearing controls (Button, TextBlock) use their visible text automatically.
  - "Most built-in controls create their automation peers automatically". Custom controls may need `OnCreateAutomationPeer`.
  - On Windows, `AccessibilityView` must be at least `Control` for Narrator to see landmarks.
  - Source: [Avalonia accessibility docs](https://docs.avaloniaui.net/docs/app-development/accessibility)
- **API surface.** It includes `ControlAutomationPeer`, `WindowAutomationPeer` and `UnrealizedElementAutomationPeer` (for virtualized items). — [Avalonia AutomationPeer API](https://docs.avaloniaui.net/api/avalonia/automation/peers/automationpeer); [Avalonia.Automation.Peers namespace](https://api-docs.avaloniaui.net/docs/N_Avalonia_Automation_Peers)

### Inferences
- **x:Name.** The docs do not say whether `x:Name` maps to AutomationId. In WPF it does not by default unless set via AutomationProperties. Treat AutomationId as empty unless the developer set it, and fall back to Name plus ControlType.
- **Virtualized lists.** `UnrealizedElementAutomationPeer` suggests virtualized items may not be present until scrolled into view. winrpa may need ScrollItem/scrolling before FindAll on large lists, as with WPF.
- **Third-party controls.** Custom-drawn controls (charts, DataGrid cells in third-party suites) will be the weak spots, as in Delphi.

### Gaps
- No FlaUI/pywinauto-specific Avalonia test reports or GitHub issues were found in this pass. The "Full support" claim is Avalonia's own.
- Not confirmed whether Avalonia's DataGrid exposes the Grid/Table patterns.
- No version-by-version (11.0 → 11.3) changelog for UIA fixes was found.

---

## Q6. Which toolkits are common in enterprise and healthcare desktop software?

### Takeaway
I found little authoritative market-share data. Java (Swing/AWT, Oracle Forms) is well established in hospital and imaging software, for example the open-source Weasis DICOM viewer and Oracle Forms back-office systems. Qt is the usual C++ choice for imaging and device software. These two families are the highest-value test targets for winrpa after Win32/Delphi/.NET. Flutter, Avalonia, Uno, Slint and egui are rare in installed clinical software today.

### Cited findings
- **Weasis**, a free DICOM viewer that integrates with PACS and hospital information systems via DICOM/DICOMweb, is a Java desktop app. Its 4.x line requires Java 17+. — [Weasis GitHub](https://github.com/nroduit/weasis); [weasis.org](https://weasis.org/en/)
- **UiPath** lists Oracle Forms and Fujitsu JBK among the AWT-based app types its Java extension targets. This indicates these are common enterprise automation targets. — [UiPath Extension for Java](https://docs.uipath.com/studio/standalone/2026.10/user-guide/extension-for-java)
- **Microsoft** added dedicated Java app and SWT support to Power Automate Desktop (2021–2022 release waves), which signals enterprise demand for Java desktop automation. — [PAD Java apps release plan 2021](https://learn.microsoft.com/en-us/power-platform-release-plan/2021wave1/power-automate/support-java-apps-java-applets); [PAD SWT release plan 2022](https://learn.microsoft.com/de-de/power-platform-release-plan/2022wave1/power-automate/java-automation-swt-framework-applications)

### Inferences
These come from general knowledge and were not verified in this pass.
- 3D Slicer, MITK and many vendor imaging and ultrasound workstation UIs are Qt-based. Their image viewports are VTK/OpenGL render windows that are opaque to UIA even when the surrounding Qt chrome is accessible.
- ECG review software varies: Win32/MFC, Delphi, .NET, and Java.
- The VA's CPRS EHR client is Delphi, which is relevant to winrpa's existing Delphi findings.
- **Suggested winrpa test matrix, by healthcare relevance:**
  1. Java Swing, both with and without JAB.
  2. Qt Widgets, including a custom-painted widget and an OpenGL/VTK viewport.
  3. Qt Quick (Controls 2 vs bare Rectangle/MouseArea).
  4. JavaFX.
  5. wxWidgets with wxGrid.
  6. Tkinter (8.6 and 9.1) and CustomTkinter, which are common in in-house research and lab scripts.
  7. Flutter.
  8. Avalonia / Uno.
  9. Console/TUI.
  10. Dear PyGui as the guaranteed-invisible control case.
  11. Compose Desktop, Slint, egui and GTK 4 as lower-priority novelty cases.

### Gaps
- No market-share or survey data was found on GUI toolkit use in hospital, PACS or ECG desktop software. The claims about Qt in 3D Slicer and imaging vendors, and Java in other PACS clients (such as Agfa IMPAX), were not verified with sources in this pass.
- No source on which toolkits Philips IntelliSpace ECG, GE MUSE or other ECG review clients use.
