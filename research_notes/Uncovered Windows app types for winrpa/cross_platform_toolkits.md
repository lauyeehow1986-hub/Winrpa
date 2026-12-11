# Cross-platform and non-Microsoft GUI toolkits on Windows: how to build and stress-test a CardioSys prototype for winrpa (state as of December 2026)

Scope and method:
- winrpa has already been tested against Electron, raw Win32, Lazarus LCL, Delphi VCL, WPF .NET 10 and WinForms + WebView2.
- These notes are about toolkits it has NOT covered. For each one they give:
  - (a) where it shows up in real software;
  - (b) what UI Automation (UIA) sees;
  - (c) the cheapest command-line route to a CardioSys-like prototype on this machine;
  - (d) installs, sizes and licences;
  - (e) known automation failures and fallbacks.
- These notes build on the earlier tiering in `research_notes/Windows UI frameworks for winrpa testing/cross_platform_toolkits.md`. Facts already cited there are summarised briefly, with their sources.
- Nothing was installed or downloaded.
- Commands marked "(unverified)" come from general knowledge and were not confirmed against a fetched page.

Machine facts the plans rely on (given in the brief, not re-verified):
- Windows 11 Home; .NET SDK 8 and 10.
- VS 18 Community with the C++ workload (MSVC 14.51, Windows SDK 10.0.26100).
- Python 3.14 and 3.12 (tkinter only), Node 25, Flutter 3.47.2.
- JDK 25 (`javac`), but `java` 1.8 is on PATH.
- No Rust, Go, Qt or CMake on PATH.

---

## Q1. Qt 6 Widgets and Qt Quick/QML via PySide6: how visible are they, and how do you build a prototype?

### Takeaway
PySide6 is the cheapest real-Qt prototype. Install it with `pip install PySide6-Essentials`; the Windows wheel is 81.9 MB and supports Python 3.10–3.15, including 3.14. It is LGPLv3/GPL, with a commercial option. The UIA provider is built into Qt's Windows platform plugin, so both Widgets and QML are UIA-visible with no switch to turn on. QML is the weak side:
- plain Text, Rectangle and MouseArea items need `Accessible.*` properties;
- there are open Narrator regressions in Qt 6 QML.
AutomationId exists only if developers set `objectName` on the object and all of its ancestors.

### Cited findings
- **Package facts:**
  - PySide6-Essentials 6.12.1 was released 1 Dec 2026. It requires Python ">=3.10, <3.16". It is a single `cp310-abi3-win_amd64` wheel of 81.9 MB.
  - Licence: "LGPL-3.0-only OR GPL-2.0-only OR GPL-3.0-only", and also available under a commercial licence.
  - Source: [PyPI PySide6-Essentials](https://pypi.org/project/PySide6-Essentials/)
- **UIA support:**
  - Qt uses UI Automation on Windows. The MSAA backend was replaced by UIA in Qt 5.11 with no application changes needed. — [Qt 6 accessibility](https://doc.qt.io/qt-6.2/accessible.html); [qtbase uiautomation plugin](https://code.qt.io/cgit/qt/qtbase.git/log/src/plugins/platforms/windows/uiautomation) (from earlier notes)
  - The UIA AutomationId is built from the `objectName()` chain of the object and its parents. It stops at the first ancestor whose name is empty. — [qwindowsuiamainprovider.cpp](https://contribute.qt-project.org/doc/d9/db4/qwindowsuiamainprovider_8cpp_source.html); [Qt forum: Automation IDs in QML](https://forum.qt.io/post/814074)
- **QML accessibility:**
  - QML items get accessibility metadata through the `Accessible` attached type (`Accessible.role`, `Accessible.name`, and so on). — [Accessible QML Type (Qt 6.11)](https://doc.qt.io/qt-6.11/qml-qtquick-accessible.html); [Qt Quick accessibility](https://doc.qt.io/qt/accessible-qtquick.html)
  - PySide6 exposes the same `QAccessible` API as C++ Qt. — [PySide6 QAccessible docs](https://doc.qt.io/qtforpython-6/PySide6/QtGui/QAccessible.html)
- **Known QML failures:**
  - QTBUG-108272: under Qt 6, Narrator reads only the last of several QML Text/Label elements, and roles set on Labels are ignored. Qt 5.15 worked. — [QTBUG-108272](https://bugreports.qt.io/browse/QTBUG-108272)
  - A Qt forum thread reports that screen readers (AccExplorer32, Narrator) do not recognise QML elements when the top-level window is a QML `Window` object. — [Qt forum post 249307](https://forum.qt.io/post/249307)
  - Combo boxes lacked the ExpandCollapse pattern, now fixed. — [QTBUG-103591](https://bugreports-test.qt.io/browse/QTBUG-103591) (earlier notes)
- **File dialogs:**
  - "By default, QFileDialog uses the platform's native file dialog if available."
  - For `getSaveFileName`: "On Windows, and macOS, this static function uses the native file dialog and not a QFileDialog."
  - `DontUseNativeDialog` switches to "the widget-based one provided by Qt".
  - Source: [QFileDialog (Qt 6)](https://doc.qt.io/qt-6/qfiledialog.html)

### Inferences
- **Does PySide6 support QML accessibility on Windows?** Yes. QML accessibility is implemented in the Qt C++ libraries that the wheel bundles, so a PySide6 QML app uses the same UIA provider as C++ Qt. No PySide-specific source states this directly; it follows from PySide6 wrapping Qt's libraries. Unverified detail: QtQuick is in PySide6-Essentials, not Addons, so the 81.9 MB wheel should be enough for both Widgets and QML. Confirm with `python -c "import PySide6.QtQuick"` after install.
- **Cheapest prototype (unverified commands):**
  - Install: `py -3.12 -m venv qtenv && qtenv\Scripts\pip install PySide6-Essentials`.
  - Build two apps against the same CardioSys script:
    - `cardiosys_qtwidgets.py`: a QMainWindow with a login QDialog, QLineEdit search, QTableView results, QTabWidget record, QMessageBox warnings, and `QFileDialog.getSaveFileName` → QPdfWriter/QPrinter export.
    - `cardiosys_qml.py` + `main.qml`: QQmlApplicationEngine with Qt Quick Controls.
  - Freeze each with PyInstaller (`pip install pyinstaller`; `pyinstaller --onedir cardiosys_qtwidgets.py`) or Nuitka for a portable exe. Unverified.
  - Use Python 3.12 if PyInstaller support for 3.14 lags. Unverified.
- **Stress variants worth building:**
  - (1) objectName set everywhere vs never, to show AutomationId presence and absence;
  - (2) QML built from Controls vs bare Rectangle/MouseArea "buttons" with and without `Accessible.name`;
  - (3) a custom-painted QWidget grid, the Qt analogue of Delphi's TStringGrid;
  - (4) `QFileDialog.Option.DontUseNativeDialog` on vs off. Per the docs this toggles between the native IFileDialog that winrpa already handles and a Qt-widget Save dialog that lives inside the app's UIA tree. Both exist in real apps;
  - (5) a QML `Window` root vs `ApplicationWindow` root, to reproduce the forum report.
- **Expected UIA shape (general knowledge):**
  - Top-level class names are `Qt6QWindowIcon` (or similar).
  - Widgets are "alien", so there is one HWND per top-level window and child controls have no HWND.
  - Standard widgets expose Invoke, Value, Selection and ExpandCollapse patterns.
- **Licensing:** LGPL is fine for an internal test fixture. Commercial Qt is only relevant if the prototype were distributed with static linking or modified Qt.

### Gaps
- Whether QTBUG-108272 is fixed in Qt 6.12 was not established.
- The size of PySide6-Addons, and whether QtQuick lives in Essentials, was not confirmed from PyPI.
- No healthcare-specific Qt usage was sourced in this pass. General knowledge, unverified: 3D Slicer and MITK are Qt-based, and many ultrasound/imaging workstation UIs are Qt.

---

## Q2. Flutter Windows desktop (3.47.2 installed): what else is needed, and what does UIA see?

### Takeaway
Nothing else needs installing. The VS "Desktop development with C++" workload (`Microsoft.VisualStudio.Workload.NativeDesktop`) is the only stated prerequisite, and `flutter doctor -v` and `flutter devices` confirm it. Accessibility is MSAA/IAccessibleEx-first and switches on only when the window receives `WM_GETOBJECT`. The native UIA root provider has been behind the compile flag `FLUTTER_ENGINE_USE_UIA`, which is off by default, and no 2026 source shows that changing. winrpa must "wake" Flutter and re-query, and should expect LegacyIAccessible/DoDefaultAction rather than rich patterns.

### Cited findings
- **Prerequisites:** Visual Studio with the "Desktop development with C++" workload (`Microsoft.VisualStudio.Workload.NativeDesktop`). Validate with `flutter doctor -v` and `flutter devices`, which should list a `windows` device. — [Flutter Windows setup](https://docs.flutter.dev/platform-integration/windows/setup)
- **Build and output:**
  - Build with `flutter build windows`. The executable lands in `build\windows\runner\<build mode>\`, named by `BINARY_NAME` in `windows/CMakeLists.txt`.
  - Ship all `.dll` files plus the `data` folder (`app.so`, `icudtl.dat`) and the VC++ runtime (`msvcp140.dll`, `vcruntime140.dll`, `vcruntime140_1.dll`) application-local.
  - The `msix` pub package gives MSIX packaging.
  - The runner is a C++ Win32 host (`main.cpp`) and can be opened in Visual Studio.
  - Source: [Flutter: Build a Windows app](https://docs.flutter.dev/platform-integration/windows/building)
- **Wake-up behaviour:**
  - The engine turns semantics on when Windows sends `WM_GETOBJECT` for `OBJID_CLIENT` or `UiaRootObjectId`. The source says: "we enable semantics in Flutter if Windows issues queries for MSAA COM objects".
  - The UIA return path is inside `#ifdef FLUTTER_ENGINE_USE_UIA` with "TODO(schectman): UIA is currently disabled by default".
  - Sources: [flutter_window.cc](https://api.flutter.dev/windows-embedder/flutter__window_8cc_source.html); [engine window.cc snapshot](https://flutter.googlesource.com/mirrors/engine/+/2d6803cebd8e337233c3de3d6d16844749746aed/shell/platform/windows/window.cc)
- **What the nodes implement:** `AXPlatformNodeWin` provides MSAA IAccessible plus IAccessibleEx. AutomationId is taken from `SemanticsNode::identifier`, which Dart sets with `Semantics(identifier: ...)`. — [Accessibility on Windows (engine docs)](https://flutter.googlesource.com/mirrors/flutter/+/HEAD/docs/platforms/desktop/windows/Accessibility-on-Windows.md)
- **Platform comparison:** Linux enables semantics at startup; Windows enables them on query. — [flutter/flutter #196280](https://github.com/flutter/flutter/issues/196280)
- **2026 status:** A December 2026 search found no evidence that UIA was switched on by default. Tracking issue: flutter/flutter#114547. — [search result: engine docs mirror](https://flutter.googlesource.com/mirrors/flutter/+/HEAD/docs/platforms/desktop/windows/Accessibility-on-Windows.md)

### Inferences
- **Output path conflict:** the docs show `build\windows\runner\Release`, but recent Flutter versions (general knowledge) write to `build\windows\x64\runner\Release`. Check after the first build.
- **Cheapest prototype (unverified commands):**
  - Create: `flutter create --platforms=windows cardiosys_flutter`.
  - Write `lib/main.dart` with:
    - login fields (`TextField`), a search box, a `DataTable` of results;
    - a `TabBar` record view and `showDialog` warnings;
    - an export through the `file_selector` plugin's `getSaveLocation()` (native IFileDialog) plus the `pdf` package.
  - Build and run: `flutter build windows --release`, then run `build\windows\x64\runner\Release\cardiosys_flutter.exe`.
  - The plugins come from pub.dev at `flutter pub get` time, which is a network fetch.
- **Variants:**
  - (1) wrap key widgets in `Semantics(identifier: 'btnLogin', ...)` vs none, to show AutomationId present vs absent;
  - (2) icon-only buttons with no tooltip, which have no Name;
  - (3) a `CustomPaint` ECG strip, which is opaque;
  - (4) dialogs drawn by Flutter (`showDialog`), which are in-canvas and not separate windows, vs the native Save dialog.
- **winrpa coping strategy:**
  - (a) Call `ElementFromHandle` on the `FLUTTERVIEW` child, wait for the child count to exceed 0, then re-walk the tree.
  - (b) Use LegacyIAccessible `DoDefaultAction` in place of Invoke.
  - (c) Typing into TextFields probably needs focus plus SendInput, because a ValuePattern may not be available through the IAccessibleEx bridge. Unverified; measure it.
  - (d) Flutter dialogs do not create a `#32770` window, so the dialog watcher must look for in-tree nodes.
- **Real-world use:** I found no sourced hospital or lab Windows-desktop Flutter apps. Flutter desktop is mostly consumer and internal tools, which is low priority but cheap to build here.

### Gaps
- The current `FLUTTER_ENGINE_USE_UIA` default in Flutter 3.47.x is unconfirmed.
- No measured latency from first `WM_GETOBJECT` to a populated tree.
- No RPA vendor (UiPath, Power Automate) documentation on Flutter desktop was found.

---

## Q3. Avalonia 11/12 and Uno Platform: build from `dotnet new`, licences, and UIA quality

### Takeaway
Both are one `dotnet new` away on this machine:
- **Avalonia:** `dotnet new install Avalonia.Templates` then `dotnet new avalonia.mvvm`. Needs .NET 8+.
- **Uno:** `dotnet new install Uno.Templates` then `dotnet new unoapp -preset=blank`. Optionally run `uno-check` first.

Both use WPF-style AutomationPeers and document full Windows UIA support. Avalonia from 11; Uno's Skia-on-Win32 renderer gained screen-reader support in 6.6 (2026). Both draw into a single HWND, so element access is UIA-only.

Licences:
- The Avalonia core is open source, but some useful controls (TreeDataGrid, WebView, Media Player) are in the paid tooling tier.
- With Avalonia 12, Avalonia retired the "Accelerate" brand.
- Uno core is open source. Its paid "Studio" tooling is not needed for a prototype; this licence detail is not confirmed in this pass.

### Cited findings
- **Avalonia install:**
  - Commands: `dotnet new install Avalonia.Templates`; `dotnet new avalonia.mvvm -o MyApp`; `cd MyApp`; `dotnet run`. The quick start assumes .NET 8+.
  - The docs navigation includes "Avalonia 12 breaking changes".
  - Source: [Avalonia install docs](https://docs.avaloniaui.net/docs/get-started/install)
- **Avalonia accessibility:**
  - Windows UIA "Full support". Most built-in controls create peers automatically, and custom controls override `OnCreateAutomationPeer`.
  - `AutomationProperties.AutomationId` is "a stable identifier for UI automation testing".
  - `UnrealizedElementAutomationPeer` exists for virtualised items.
  - Sources: [Avalonia accessibility](https://docs.avaloniaui.net/docs/app-development/accessibility); [AutomationPeer API](https://docs.avaloniaui.net/api/avalonia/automation/peers/automationpeer) (earlier notes)
- **Avalonia licensing:**
  - Avalonia announced it is "retiring the Avalonia Accelerate brand" alongside Avalonia 12. — [Avalonia blog: Retiring Accelerate](https://avaloniaui.net/blog/retiring-accelerate); [Avalonia 12 announcement](https://avaloniaui.net/blog/avalonia-12)
  - The Community tier listed WebView, Media Player, Markdown viewer, TreeDataGrid and On-Screen Keyboard. It requires an Avalonia account, has no offline keys and has non-optional telemetry. — [Accelerate Community Edition docs](https://docs.avaloniaui.net/accelerate/community)
  - Earlier pricing posts and a Jan 2026 rent-to-own post exist. Prices were reported as €299 Business and €599 Enterprise, but the search-result summary was inconsistent on dates, so recheck. — [Flexible pricing, Jan 2026](https://avaloniaui.net/blog/introducing-flexible-pricing-for-avalonia-accelerate); [GitHub discussion #19804](https://github.com/AvaloniaUI/Avalonia/discussions/19804)
- **Uno install:**
  - Commands: `dotnet new install Uno.Templates`; `dotnet new unoapp -preset=blank -o test` (or `-preset=recommended`); `dotnet new unoapp -h` lists the options.
  - Templates are per .NET CLI version; a `global.json` mismatch gives "No templates found".
  - `dotnet tool update -g uno.check` then `uno-check --target desktop`.
  - The `unoapp` template targets "desktop (Windows, macOS, Linux) and the Windows App SDK".
  - Source: [Uno: dotnet new get-started](https://platform.uno/docs/articles/get-started-dotnet-new.html)
- **Uno accessibility:**
  - Uno 6.6 (Aug 2026) added screen-reader support for Skia-rendered apps on Windows.
  - Win32/Skia peers appear as UIA provider nodes with no manual activation.
  - AutomationProperties (Name, AutomationId, ...) map to UIA.
  - Sources: [Uno accessibility](https://platform.uno/docs/articles/features/accessibility/index.html); [Uno AutomationProperties](https://platform.uno/docs/articles/features/accessibility/automation-properties.html); [InfoQ, Aug 2026](https://infoq.com/news/2026/08/uno-platform-6-6) (earlier notes)

### Inferences
- **Cheapest prototypes (unverified beyond the template commands):**
  - **Avalonia:** `dotnet new avalonia.app -o CardioSys.Avalonia` (or `avalonia.mvvm`). Add a login Window, a DataGrid (the `Avalonia.Controls.DataGrid` NuGet is free), a TabControl, and a custom Window as the warning dialog. Use `StorageProvider.SaveFilePickerAsync` for Save As; it is expected to show the native Win32 IFileDialog, but this is unverified. Publish with `dotnet publish -c Release -r win-x64 --self-contained`.
  - **Uno:** `dotnet new unoapp -preset=blank -o CardioSys.Uno`, then pick the Skia desktop head (run `dotnet new unoapp -h` to see the platform/renderer switches in the installed template version).
  - Both are a natural fit next to the existing WPF build: port the WPF XAML with minimal changes.
- **Stress variants:**
  - (1) AutomationId set vs unset;
  - (2) a large virtualised list, to test unrealised peers and the need to scroll before FindAll;
  - (3) a custom-drawn ECG `Control.Render` override with no peer;
  - (4) Uno built on WinAppSDK vs on Skia/Win32. The WinAppSDK head is just WinUI 3, so its UIA comes from Microsoft; the Skia head uses Uno's own peers.
- **Avalonia 11 vs 12:** use 11.x LTS or 12, whichever the template installs. The UIA layer has been stable across both, per the docs.
- **Real-world use (general knowledge, unverified):** Avalonia is used in JetBrains tools and some industrial and medical device UIs. No healthcare source was found.

### Gaps
- No exact Avalonia 12 release date, and no confirmed current Uno version or licence text, was fetched.
- No third-party (FlaUI, pywinauto, UiPath) report on Avalonia or Uno Skia UIA behaviour was found.
- Whether Avalonia's DataGrid exposes Grid/Table patterns is unconfirmed.

---

## Q4. Java Swing and JavaFX (JDK 25 installed): Access Bridge steps, OpenJFX download, and RPA handling

### Takeaway
**Swing** is UIA-invisible beyond one `SunAwtFrame` window. Its accessibility reaches Windows only through Java Access Bridge (JAB), a separate API:
- enable it with `jabswitch -enable`, which writes `%USERPROFILE%\.accessibility.properties`;
- restart both the assistive technology and the Java app;
- test with the JDK's `jaccessinspector` / `jaccesswalker`.

**JavaFX** implements UIA natively (JEP 204) and does not use JAB. It has rich patterns (Invoke, Value, Selection, Grid/Table). However, its UIA AutomationId is a generated, creation-order "JavaFX<n>" counter, and `Node.setId()` is ignored, so AutomationId is useless as a stable selector. JavaFX is now a separate OpenJFX download (latest linked version: JavaFX 27; GPL with Classpath exception), distributed as SDK, jmods or Maven artifacts from Gluon.

**Build note:** `javac` from JDK 25 is available, but `java` on PATH is 1.8. Run apps with the JDK 25 `bin\java.exe` explicitly.

### Cited findings
- **JAB setup:**
  - JAB is enabled with `jabswitch -enable`, which writes `.accessibility.properties` in the user's home directory. "the assistive technology must support the Java Access Bridge" for it to have any effect.
  - The JDK ships `jaccessinspector` and `jaccesswalker` for testing. After enabling, restart the AT and the Java apps.
  - Sources: [jabswitch man page](https://docs.oracle.com/en/java/javase/24/docs/specs/man/jabswitch.html); [Oracle: Enabling and Testing JAB (Java 26)](https://docs.oracle.com/en/java/javase/26/access/enabling-testing-java-access-bridge.html); [JAB overview](https://docs.oracle.com/en/java/javase/22/access/java-access-bridge-overview.html)
- **JavaFX accessibility:**
  - "JavaFX will implement the standard operating-system API so no special shared library such as the Java Access Bridge is required." — [JEP 204](https://openjdk.org/jeps/204)
  - "JavaFX does not use AccessBridge". — [openjfx-dev 2023-03](https://mail.openjdk.org/pipermail/openjfx-dev/2023-March/039067.html)
  - JAWS failed because JavaFX answered only UIA, not MSAA (fixed). — [JDK-8096572](https://bugs.openjdk.org/browse/JDK-8096572)
- **OpenJFX distribution:**
  - The site links JavaFX 27 docs and release notes. It is available "as a platform-specific SDK, as a number of jmods, and as a set of artifacts in Maven Central", with downloads at gluonhq.com.
  - Licence: GPL with the Classpath exception.
  - Source: [openjfx.io](https://openjfx.io/)
- **What JavaFX's UIA provider returns** (current `WinAccessible.java`):
  - **AutomationId** is a generated counter, `variant.bstrVal = "JavaFX"+id;` where `id` comes from `idCount++` in the constructor. The comment says it is "Not required but useful for debugging". The node's `setId()` is not used.
  - **Name** comes from the node's TEXT attribute, falling back to the LABELED_BY node. TEXT_FIELD, TEXT_AREA and COMBO_BOX start with a null name.
  - **ClassName** has no case and returns nothing.
  - **Patterns:**
    - Invoke: buttons, menu items, hyperlinks;
    - Value: text fields, text areas, combo boxes, spinners;
    - Selection and SelectionItem: tab panes, lists, tables, trees;
    - Grid/GridItem and Table/TableItem: TableView and TreeTableView;
    - ExpandCollapse, Toggle, Scroll/ScrollItem, Text, RangeValue.
  - Source: [openjdk/jfx WinAccessible.java (master)](https://raw.githubusercontent.com/openjdk/jfx/master/modules/javafx.graphics/src/main/java/com/sun/glass/ui/win/WinAccessible.java)
- **JavaFX identifiers in test tools:** Silk4J notes that all JavaFX controls carry a generated attribute value of the form `JavaFX<number>`, which is why explicit IDs matter. — [Micro Focus Silk4J UIA options](https://www.microfocus.com/documentation/silk-test/210/en/silk4j-help-en/GUID-A44DD16C-FCBD-43AC-BCF4-5A0512C879C5.html)
- **RPA vendor handling** (earlier notes):
  - UiPath's Java extension (Java 3–24, injection by default) covers AWT/Swing, Oracle Forms and Fujitsu JBK. Its symptom of a broken extension is "the entire window is selected". — [UiPath Extension for Java 2026.10](https://docs.uipath.com/studio/standalone/2026.10/user-guide/extension-for-java)
  - Power Automate Desktop uses its own agent (Attach API or `-javaagent:PAD.JavaBridge.jar`) and tells users to *disable* JAB. — [PAD Java automation](https://learn.microsoft.com/en-us/power-automate/desktop-flows/how-to/java); [PAD troubleshooting](https://learn.microsoft.com/en-us/troubleshoot/power-platform/power-automate/cannot-access-java-application-elements)
  - The open-source JAB client is `java-access-bridge-wrapper` (Python, used by Robocorp). — [PyPI](https://pypi.org/project/java-access-bridge-wrapper/0.9.7)
  - Compose Multiplatform Desktop relies on JAB on Windows and needs the `jdk.accessibility` module in the runtime. — [Kotlin docs](https://kotlinlang.org/docs/multiplatform/compose-desktop-accessibility.html)
- **Real-world:** Weasis is a Java desktop DICOM viewer that integrates with PACS/HIS. — [Weasis GitHub](https://github.com/nroduit/weasis); UiPath names Oracle Forms as a target. — [UiPath](https://docs.uipath.com/studio/standalone/2026.10/user-guide/extension-for-java)

### Inferences
- **Swing prototype (zero new installs, unverified commands):**
  - Write a single `CardioSysSwing.java` with a JFrame, a login JDialog, JTextField search, a JTable, a JTabbedPane, `JOptionPane.showConfirmDialog` warnings, and `JFileChooser.showSaveDialog` export (write a minimal PDF by hand or a text file).
  - Compile and run: `"%JAVA_HOME%\bin\javac" CardioSysSwing.java && "%JAVA_HOME%\bin\java" CardioSysSwing`, using JDK 25 explicitly rather than the 1.8 on PATH. Package with `jpackage --type app-image` (JDK 25).
  - **Key difference from every other toolkit tested so far:** `JFileChooser` and `JOptionPane` are Java-drawn, so even the Save As dialog is invisible to UIA. That is a very different stress case from native `#32770`.
- **Swing test matrix:**
  - (1) JAB off → UIA sees one opaque frame; drive with keyboard and image matching;
  - (2) JAB on → UIA unchanged, so a JAB client is needed. Use `jaccessinspector` as the oracle;
  - (3) the Windows look-and-feel (`UIManager.setLookAndFeel(...WindowsLookAndFeel)`) only changes pixels, not accessibility.
- **JavaFX prototype (needs the OpenJFX SDK, roughly tens of MB; size not sourced):**
  - Compile: `javac --module-path <javafx-sdk>\lib --add-modules javafx.controls CardioSysFX.java`, then run with the same flags (unverified commands).
  - Use `FileChooser.showSaveDialog`, expected to be the native IFileDialog (unverified), and `Alert` for warnings, which is a separate JavaFX Stage window.
  - **Key JavaFX stress point (from source):** AutomationId is "JavaFX<n>", where n is a creation-order counter. It changes whenever the scene builds nodes in a different order, or a dialog is opened twice in one session. winrpa selectors for JavaFX must use Name + ControlType + tree path, never AutomationId. `setAccessibleText(...)` is the developer's lever for Name, and `setId()` has no UIA effect.
  - Build a variant that opens the same dialog twice, to demonstrate AutomationId drift.
- **winrpa options for Swing:**
  - (a) Keyboard plus OCR fallback;
  - (b) a JAB backend via `WindowsAccessBridge-64.dll` (C shim or reticulate + `java-access-bridge-wrapper`), which needs JAB enabled before the app starts;
  - (c) do not try agent injection.
  - JAB enablement is per user and may be blocked by IT on hospital desktops.

### Gaps
- AutomationId behaviour was confirmed from `WinAccessible.java` on the master branch only. Releases before JavaFX 11 were not checked, though the 11 source declares the same constant.
- No current JavaFX version, release date, or download size (SDK zip / jmods) was captured; openjfx.io only linked JavaFX 27.
- No primary Inspect/FlaUI capture of a Swing frame with JAB on vs off.

---

## Q5. Web-runtime alternatives that change the process model: Tauri 2, Neutralinojs, Wails, CEF/CefSharp

### Takeaway
All four render through Chromium (or WebView2 = Chromium), so winrpa's existing CDP path applies. What differs is how you obtain the CDP port and the process tree:
- **Tauri 2, Wails v3 and Neutralinojs** all use the system WebView2. CDP is enabled from outside with `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=NNNN` or the `HKCU\Software\Policies\Microsoft\Edge\WebView2\AdditionalBrowserArguments` registry policy. One port is shared by all WebView2 controls in a process.
- **CefSharp** embeds its own Chromium. Per Ranorex, the `--remote-debugging-port` command-line switch does not work for CefSharp apps; the developer must set `CefSettings.RemoteDebuggingPort` in code. So a shipped CefSharp app without it is CDP-closed, and UIA on its WPF variant may see only an image.

Toolchain cost:
- Tauri needs Rust (rustup + MSVC). Several GB is plausible, but no official size was found.
- Wails v3.0.0 (stable) needs Go 1.26+.
- Neutralinojs needs only Node/npm, which is already installed.
- CefSharp needs only NuGet + .NET, which is already installed.

### Cited findings
- **Tauri 2 prerequisites on Windows:**
  - MSVC Build Tools with "Desktop development with C++"; WebView2 (present on Windows 10 1803+).
  - Rust via `winget install --id Rustlang.Rustup`, with the MSVC host triple; `rustup default stable-msvc` if Rust is already present.
  - VBSCRIPT only for MSI bundles.
  - No sizes are given.
  - Source: [Tauri v2 prerequisites](https://v2.tauri.app/start/prerequisites/)
- **Rust size (no official figure):**
  - An unofficial guide suggests at least 2 GB free for Rust plus MSVC. — [rust-pc guide](https://rust-pc.github.io/install-rust-on-windows.html)
  - A Rust forum user reports the rustup cache using 9 GB and suggests 20–25 GB to be comfortable. — [users.rust-lang.org](https://users.rust-lang.org/t/installing-microsoft-c-build-tools/133170)
  - These are low-quality and conflicting; treat them as rough estimates.
- **WebView2 CDP:**
  - Set `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS` to `--remote-debugging-port=<port> --remote-allow-origins=*`. If several WebView2 apps run at once, the port is occupied. — [Ranorex WebView2 article](https://support.ranorex.com/hc/en-us/articles/38109878149137)
  - Registry alternative: `HKCU\Software\Policies\Microsoft\Edge\WebView2\AdditionalBrowserArguments`, value `<myApp.exe> = --remote-debugging-port=9222`. The CDP port is shared by all WebView2 controls and uses a single port number. — [MS Learn: Debug WebView2 with VS Code](https://learn.microsoft.com/en-us/microsoft-edge/webview2/how-to/debug-visual-studio-code)
- **Neutralinojs:**
  - In window mode it uses WebView2 on Windows.
  - Config keys: `modes.window.webviewArgs` (extra WebView2 browser arguments), `modes.window.enableInspector`, `modes.window.openInspectorOnStartup`, `modes.window.title`.
  - `tryFallbackModes` falls back to another mode, for example if "WebView2 runtime isn't installed".
  - Source: [neutralino.config.json docs](https://neutralino.js.org/docs/configuration/neutralino.config.json/)
  - **CLI:** install with `npm i -g @neutralinojs/neu`, then `neu create myapp` (minimal template by default).
  - **Build:** `neu build` writes `dist/`, with a Windows binary named `myapp-win_x64`. `--embed-resources` embeds the resources instead of a separate `resources.neu`. `--release` makes a portable ZIP. NSIS installers are supported.
  - Sources: [neu CLI](https://neutralino.js.org/docs/cli/neu-cli); [Distribution overview](https://neutralino.js.org/docs/distribution/overview); [npm @neutralinojs/neu](https://www.npmjs.com/package/@neutralinojs/neu)
- **Wails:**
  - v3.0.0 is announced as stable and requires Go 1.26+ (older docs say 1.25; conflict noted).
  - Install: `go install github.com/wailsapp/wails/v3/cmd/wails3@v3.0.0`, then `wails3 setup` / `wails3 doctor`.
  - It uses the platform's native WebView; on Windows that is WebView2 via the internal binding `v3/internal/webview2`.
  - Sources: [Wails v3.0.0 release (newreleases mirror)](https://newreleases.io/project/github/wailsapp/wails/release/v3.0.0); [Wails v3 install docs](https://v3.wails.io/quick-start/installation/); [v3 changelog](https://docs-preview.wails.io/changelog/)
- **CefSharp:**
  - For CefSharp apps "the command line argument does not work. Instead, enable the remote debugging port in the source code". — [Ranorex CEF testing](https://supportdesk.ranorex.com/hc/en-us/articles/22467515213853-Testing-of-CEF-applications)
  - `CefSettings.RemoteDebuggingPort` accepts 1024–65535. — [CefSharp CefSettingsBase API](https://cefsharp.github.io/api/104.4.x/html/T_CefSharp_CefSettingsBase.htm)
  - Accessibility: `--force-renderer-accessibility` enables it for all browsers, or `SetAccessibilityState` enables it per browser. It may cost performance. — [CefSharp example code](https://code.morphllm.com/cefsharp/CefSharp/raw/branch/master/CefSharp.Core/CefSettingsBase.cs)
  - A WPF `Experimental.Accessibility.AccessibilityHandler` exists (API 130.1). — [CefSharp WPF AccessibilityHandler](https://cefsharp.github.io/api/130.1.x/html/T_CefSharp_Wpf_Experimental_Accessibility_AccessibilityHandler.htm)
  - Failure report: with CefSharp.Wpf 97, UIA tools still saw the browser as an image after setting the flag, and AccessibilityHandler gave mispositioned items. Tracking issue: CefSharp #2053. — [Stack Overflow 71226559 (archived)](https://kaweah.freedombox.rocks/kiwix/stackoverflow.com_en_all_2023-11/questions/71226559/ui-automation-of-cefsharp-window-not-possible)
  - Test tools (SmartBear TestComplete/TestLeft) document their own CEF support. — [TestLeft CEF](https://support.smartbear.com/testleft/docs/using/configuring/web-apps/cef.html)
- **Chromium native UIA:** Chromium has shipped native UIA support on Windows, which is relevant to WebView2 and CEF content trees. — [Chrome blog: Native UI Automation for Windows in Chromium](https://developer.chrome.com/blog/windows-uia-support-update?hl=en)

### Inferences
- **Recommended order, cheapest first:**
  1. **Neutralinojs.** Run `npm i -g @neutralinojs/neu && neu create cardiosys && neu build --release`, then reuse the existing Electron CardioSys HTML/JS. Its process model differs from Electron: a small native binary hosts WebView2 and talks to JS over a WebSocket. The Save dialog comes from `Neutralino.os.showSaveDialog`, expected to be native (unverified).
  2. **CefSharp WinForms and CefSharp WPF** via NuGet (`CefSharp.WinForms` / `CefSharp.Wpf.NETCore`). Build two variants: `RemoteDebuggingPort` set vs not set. This tests the "CDP closed, UIA weak" case that real vendor apps present. Note that CefSharp packages pull roughly 100–200 MB of CEF binaries (size unsourced).
  3. **Wails v3**, if Go is installed.
  4. **Tauri 2**, if Rust is installed.
  Both Wails and Tauri are WebView2 apps, like the WinForms+WebView2 build already tested. Their main new stress is a different host process name, a hidden dev server in debug builds, and Rust/Go-native file dialogs (`rfd` / Wails dialogs, expected to be IFileDialog). Lower marginal value per GB.
- **Implication for winrpa:**
  - For WebView2-family apps, winrpa should support setting `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS` (or the registry policy) before launch and discovering the port, while handling port collisions when several WebView2 apps run.
  - For CefSharp, winrpa must fall back to UIA of Chromium's native provider (WinForms variant, likely fine) or to image/keyboard (WPF offscreen variant).
- **Real-world:** ArcGIS Pro's SDK documents CefSharp-based browser controls, so CEF appears in enterprise desktop software. — search hit [pro.arcgis.com SDK reference](https://pro.arcgis.com/en/pro-app/2.7/sdk/api-reference/topic27859.html) (content not fetched)

### Gaps
- No official Rust toolchain disk size. Measure after install, or estimate about 1–1.5 GB for the stable-msvc toolchain plus registry cache. That estimate is unsourced.
- The current Neutralinojs runtime and CLI version numbers were not captured.
- The Wails v3.0.0 release date was not confirmed.
- No source confirms whether Tauri/Wails/Neutralino builds ignore `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS`. Apps can set their own environment or user data folder, so test it.

---

## Q6. Python GUIs: Tkinter, CustomTkinter, wxPython, Dear PyGui, Kivy

### Takeaway
These are the cheapest prototypes, since all are pip-installable into the existing Python 3.12/3.14. They span the full spectrum:
- **wxPython:** native Win32 child HWNDs. Good, like the raw Win32 build already tested, except for generic controls such as wxGrid and wxDataViewCtrl.
- **Tkinter (Tk 8.6.15 under py 3.12; Tk 9.0.4 under py 3.14, both checked locally):** real HWNDs but no accessibility provider. Tk accessibility only arrives in 9.1.
- **CustomTkinter:** canvas-drawn on Tk, so it is invisible.
- **Kivy:** OpenGL-drawn with no UIA provider, so it is invisible.
- **Dear PyGui:** Dear ImGui underneath, immediate-mode, so it is invisible.

The last three are the "guaranteed invisible" control cases that force winrpa's image/OCR/keyboard fallbacks.

### Cited findings
- **Tk:**
  - Tk 8.6 has no accessibility support. TIP 733 adds MSAA accessibility (`tkWinAccessibility.c`) in Tk 9.1; the author chose not to implement full UIA. — [tcl-core mailing list](https://sourceforge.net/p/tcl/mailman/message/59245775); [Debian Tk 9.1 accessible.3tk](https://dyn.manpages.debian.org/experimental/tk9.1-doc/accessible.3tk.en.html) (earlier notes)
- **wxWidgets:**
  - wxAccessible wraps MSAA, and custom windows must supply their own. — [wxWidgets accessibility tutorial](https://wxwidgets.org/docs/tutorials/accessibility/)
  - wxGrid only got "basic accessibility support" in 2024 (PR #24368). — [wxWidgets blog, Jun 2024](https://wxwidgets.org/blog/2024/06/great-grid-upgrades)
  - wxTreeListCtrl (generic wxDataViewCtrl) did not work with Narrator. — [wxWidgets forum](https://forums.wxwidgets.org/viewtopic.php?p=197247)
- **Kivy:**
  - Kivy has nothing for screen readers and "doesn't work with standard application automation tools". The issue suggests becoming a UIA provider via pywin32. — [kivy/kivy #2820](https://github.com/kivy/kivy/issues/2820)
  - A Kivy developer said in Nov 2020 that no integration exists and no one was working on it (pointing to #5836). — [python mobile-sig, Nov 2020](https://www.python.org/pipermail/mobile-sig/2020-November/000213.html)
- **Dear ImGui / Dear PyGui:**
  - ImGui-made UI "is not discoverable by screen readers"; tracked in ImGui #4122. — [vvvv forum](https://forum.vvvv.org/t/making-screen-reader-accessible-ui/22777)
  - A 2025 discussion found no accessible immediate-mode GUI. — [Ziggit](https://ziggit.dev/t/accessible-immediate-mode-guis/12210/24)
  - No Dear PyGui-specific source was found.
- **Package facts (PyPI):**
  - **wxPython 4.3.2** (13 Oct 2026). win_amd64 wheels for cp310–cp315, including cp314; the cp314 wheel is 19.7 MB. Licence: "LGPL-2.0-or-later WITH WxWindows-exception-3.1". — [PyPI wxPython](https://pypi.org/project/wxPython/)
  - **Dear PyGui 2.3.1** (1 May 2026). win_amd64 wheels for CPython 3.8–3.14, including cp314, about 1.9 MB each. MIT licence. — [PyPI dearpygui](https://pypi.org/project/dearpygui/)
- **Bundled Tk on this machine:** verified locally by running `tkinter.Tcl().eval('info patchlevel')`; nothing was installed.
  - Python 3.14.7 ships Tk 9.0 (patchlevel 9.0.4).
  - Python 3.12.10 ships Tk 8.6.15.
  - Upstream moved the python.org macOS installer for 3.14 to Tcl/Tk 9.0.3 in 3.14.5 (May 2026). A 3.14 backport PR updates the Windows build to Tcl/Tk 9.0.3.
  - Sources: [discuss.python.org: 3.14 with Tcl/Tk 9.0.3](https://discuss.python.org/t/python-org-macos-installer-users-of-tkinter-python-3-14-with-tcl-tk-9-0-3-instead-of-8-6-17/107206); [cpython PR #150197](https://github.com/python/cpython/pull/150197)
  - TIP 733 accessibility is a Tk 9.1 feature (earlier notes), so neither local Python's Tkinter has any MSAA/UIA provider.
- **Analogue for custom-drawn GUIs:** a custom-drawn GUI "is just one big foreign object" to screen readers. — [SpectMorph issue #25](https://github.com/swesterfeld/spectmorph/issues/25)

### Inferences
- **Prototype commands (unverified):**
  - **Tkinter (installed):** write `cardiosys_tk.py` using ttk widgets, a `ttk.Treeview` table, a `ttk.Notebook` for tabs, `messagebox.askyesno` and `filedialog.asksaveasfilename`. On Windows, Tk's `tk_getSaveFile` and `tk_messageBox` call the native Win32 common dialogs (long-standing Tk behaviour, unsourced), so the dialogs will be UIA-visible while the main window is not.
  - **CustomTkinter:** `pip install customtkinter`, a pure-Python wheel of a few hundred KB (size unsourced). Same app with CTkButton, CTkEntry and CTkTabview. Entries wrap a Tk Entry; buttons are canvas-drawn.
  - **wxPython:** `pip install wxPython`. Version 4.3.2 has a 19.7 MB cp314 win_amd64 wheel, so it works on either local Python. Build with wx.Frame, a login wx.Dialog, wx.ListCtrl (native) plus wx.grid.Grid (generic), wx.Notebook, wx.MessageDialog and wx.FileDialog, which are native on Windows.
  - **Dear PyGui:** `pip install dearpygui` (2.3.1, 1.9 MB cp314 wheel). Everything, including its file dialog, is drawn in one DirectX window.
  - **Kivy:** `pip install kivy`, which needs SDL2/ANGLE wheels; use 3.12. The window is OpenGL with no UIA children.
- **Test value:**
  - wxPython: native controls should behave like the Win32 build, while wxGrid is an internal partial-accessibility stress case.
  - Tk 8.6: real child HWNDs with class names like `TkChild`, so FindWindow and PostMessage might work where UIA gives nothing (general knowledge, verify).
  - CustomTkinter, Dear PyGui and Kivy: pure fallback tests (OCR/template matching, coordinate clicks relative to the window, keyboard-only flows).
- **Real-world:** Tkinter and Dear PyGui are typical of in-house lab, research and instrument scripts. No sourced healthcare examples were found.

### Gaps
- The Kivy and CustomTkinter wheel sizes, and Kivy cp314 availability, were not fetched.
- No source shows how CustomTkinter widgets appear under Tk 9.1 accessibility. That is moot locally, since only Tk 9.0 and 8.6 are present.
- Whether Tk 9.0 (as opposed to 8.6) changes window class names or HWND structure in ways that affect winrpa's PostMessage path is untested. Building the same Tkinter app under py -3.12 and py -3.14 gives a free 8.6 vs 9.0 comparison.

---

## Q7. GTK 4 (MSYS2 or gvsbuild) and Dear ImGui (C++)

### Takeaway
GTK 4 on Windows is expensive to set up:
- **MSYS2:** install MSYS2, then `pacman -S mingw-w64-ucrt-x86_64-gtk4` (4.22.4-1 in MSYS2).
- **gvsbuild:** MSVC-based; `gvsbuild build gtk4` builds from source.

Accessibility on Windows exists only via the AccessKit backend added in GTK 4.18, and it depends on GTK being built with AccessKit enabled. Whether the stock MSYS2/gvsbuild builds enable it is not confirmed.

GTK 3 has no Windows accessibility and never will.

Dear ImGui (C++) has no accessibility at all. It is a cheap build with MSVC: a single-file example plus the imgui sources. It is the same "invisible" class as Dear PyGui.

### Cited findings
- **Install routes:**
  - MSYS2: `pacman -S mingw-w64-ucrt-x86_64-gtk4`, plus optional toolchain packages. — [gtk.org: Setting up GTK for Windows](https://gtk.org/docs/installations/windows/)
  - The MSYS2 package page lists GTK 4 at version 4.22.4-1. — [MSYS2 mingw-w64-gtk4](https://packages.msys2.org/base/mingw-w64-gtk4)
  - gvsbuild: `gvsbuild build gtk4`, an MSVC-based build. — [gvsbuild GitHub](https://github.com/wingtk/Gvsbuild); [gtk-rs book: Windows install](https://gtk-rs.org/gtk4-rs/git/book/installation_windows.html)
- **Accessibility:**
  - GTK 4.18 merged an AccessKit backend: "for the very first time, GTK applications can be accessible on Windows and macOS". — [GNOME Discourse: An accessibility update](https://discourse.gnome.org/t/an-accessibility-update/28809)
  - A Gajim merge request notes that "as soon as gtk4 is built with accesskit support enabled", AccessKit must be added to the environment, which implies a build-time option. — [Gajim MR 1157](https://dev.gajim.org/gajim/gajim/-/merge_requests/1157)
  - A GNOME Discourse thread asks how to use Rust GTK4 apps with NVDA on Windows, showing users still struggling. — [GNOME Discourse thread 24631](https://discourse.gnome.org/t/rust-gtk4-apps-how-to-access-applications-using-nvda-on-windows/24631)
  - GTK 3 has no Windows accessibility support and "won't get it". — [GNOME Discourse 5981](https://discourse.gnome.org/t/question-gtk3-and-gtk4-how-broken-is-accessibility-on-non-linux-platforms/5981) (earlier notes)
  - AccessKit's Windows adapter implements UIA but "doesn't yet support all possible widget types". — [AccessKit](https://github.com/AccessKit/accesskit); [accesskit crate docs](https://docs.rs/crate/accesskit/latest)
- **Dear ImGui:** not discoverable by screen readers; see Q6 sources.

### Inferences
- **GTK cost:** the MSYS2 base install plus a UCRT64 GTK4 toolchain is likely several hundred MB to over 1 GB (unsourced). Through PyGObject it is cheapest to write the app in Python inside MSYS2 (`pacman -S mingw-w64-ucrt-x86_64-python-gobject`, unverified). gvsbuild needs Python, MSVC (present), and roughly an hour of build time (unverified; gvsbuild says "a few minutes" for gtk4 once dependencies are built).
- **Value for winrpa:** medium-low. GTK on Windows is mostly GIMP, Inkscape, and some scientific and open-source tools. It is relevant only if a target lab tool is GTK-based. If built, make two variants: GTK 3 (invisible) and GTK 4.18+ with AccessKit (lazy, partial UIA), and use `GtkFileChooserNative` for the Save dialog.
- **Dear ImGui C++:** clone imgui and build `examples/example_win32_directx11` with MSVC (cl.exe is present; no CMake needed, since a .vcxproj/.sln is provided — unverified). Cheap, but adds nothing beyond Dear PyGui except proving that the result is the same in C++.

### Gaps
- Whether the MSYS2 and gvsbuild GTK 4 builds have AccessKit enabled by default is unconfirmed. If not, a custom `-Daccesskit=enabled` meson build would be needed (option name unverified).
- No measured MSYS2 or gvsbuild disk footprint.

---

## Q8. Cross-cutting: what a UI-automation library needs to cope with these toolkits, and which prototypes give the most test value per install cost

### Takeaway
These toolkits split winrpa's work into four access paths. In value-per-cost order for this machine, the prototypes to build are:
1. PySide6 Widgets + QML (82 MB pip);
2. Java Swing (no install; JDK present);
3. Flutter (no install);
4. Avalonia / Uno (dotnet new);
5. Tkinter (installed) / CustomTkinter / wxPython (19.7 MB) / Dear PyGui (1.9 MB) via pip;
6. CefSharp WinForms/WPF (NuGet);
7. Neutralinojs (npm);
8. JavaFX (OpenJFX SDK download).

Tauri, Wails and GTK 4 come last because of the Rust, Go and MSYS2 toolchain costs.

### Cited findings
- The access paths and their evidence are cited in Q1–Q7.
- **Vendor precedent for a separate Java channel:** UiPath and Power Automate both ship dedicated Java bridges/agents rather than relying on UIA. — [UiPath](https://docs.uipath.com/studio/standalone/2026.10/user-guide/extension-for-java); [PAD](https://learn.microsoft.com/en-us/power-automate/desktop-flows/how-to/java)
- **Vendor precedent for CDP in CEF and WebView2:** Ranorex requires a remote-debugging port for CEF and WebView2 apps. — [Ranorex CEF](https://supportdesk.ranorex.com/hc/en-us/articles/22467515213853-Testing-of-CEF-applications); [Ranorex WebView2](https://support.ranorex.com/hc/en-us/articles/38109878149137)

### Inferences
**The four access paths winrpa needs:**
1. **UIA, good:** Qt Widgets, Avalonia, Uno Skia, JavaFX, wxPython native controls.
2. **UIA, lazy or partial:** Flutter, QML without Accessible properties, GTK 4 + AccessKit, wxGrid, Tk 9.1 MSAA. winrpa needs:
   - a "wake and re-walk" helper: touch the root, poll until the child count is above 0 or a timeout;
   - a LegacyIAccessible / `DoDefaultAction` fallback for Invoke;
   - a focus + SendInput fallback for Value.
3. **Non-UIA semantic channel:**
   - Java Access Bridge for Swing, AWT and Compose;
   - CDP for WebView2, Tauri, Wails, Neutralino and CefSharp, with port injection via `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS` or the registry policy.
4. **No semantics:** Dear ImGui/PyGui, Kivy, CustomTkinter, Tk 8.6, GTK 3, Swing without JAB. Only these work:
   - keyboard-only flows;
   - window-relative coordinate clicks;
   - screenshot template matching or OCR;
   - clipboard read-back (Ctrl+A, Ctrl+C) to verify text fields.

**Dialog handling is no longer uniform:**
- **Native `#32770` / IFileDialog:** Qt (default), Tk, wx, JavaFX (expected), and Flutter/Tauri/Wails/Neutralino via native-dialog plugins (expected).
- **Toolkit-drawn, in-canvas:** Swing (JFileChooser/JOptionPane), Dear PyGui, Kivy, Flutter `showDialog`, QML Dialog, and Avalonia/Uno custom dialogs.
- winrpa's dialog watcher must detect both new top-level windows and new in-tree modal subtrees, and fall back to image matching for drawn dialogs.

**CardioSys parity checklist for each prototype:**
- identical AutomationId/Name conventions, where the toolkit allows;
- one custom-painted control (the ECG strip or grid);
- one toolkit-drawn modal and one native Save As;
- a "set IDs vs no IDs" build flag.
This makes cross-toolkit stress results comparable to the existing six builds.

### Gaps
- None of the install sizes for OpenJFX, CefSharp, MSYS2/GTK, the Go toolchain or the Rust toolchain were confirmed from official sources. Confirmed sizes: PySide6-Essentials 81.9 MB, wxPython 19.7 MB, Dear PyGui 1.9 MB.
- No sourced market data on these toolkits in hospital, lab or imaging software, beyond Java (Weasis, Oracle Forms) and CEF (ArcGIS Pro SDK mention).
