# Microsoft-native Windows app types not yet covered by the winrpa CardioSys suite

Scope: Microsoft UI stacks not yet tested (already tested: Electron, raw Win32 C++, Lazarus/LCL, Delphi VCL, WPF .NET 10, WinForms .NET 10 + WebView2). For each: where it shows up, its UIA behaviour and the failure modes it causes, a command-line build recipe for this machine, and what else would need installing. Research date: 2026-12-12. Nothing was installed or downloaded. The local facts come from read-only PowerShell probes of this machine, which have no URL and are marked "local probe".

## Q0. What does this machine already have for building these prototypes? (local baseline)

### Takeaway
Several prototypes can be built offline today: WinForms on .NET Framework 4.8, WPF/WinForms interop, Win32 owner-draw ListView, ATL dialogs (not MFC), elevated/UIPI variants, Excel COM/VBA, and UWP through Visual Studio 18's MSBuild. WinUI 3 and MAUI-on-Windows need a one-time NuGet restore of `Microsoft.WindowsAppSDK`, which is not in the local cache. MFC needs one Visual Studio component added. Access needs the free Access Runtime.

### Cited Findings
- **VS 18 Community** (`C:\Program Files\Microsoft Visual Studio\18\Community`) has these workloads: `ManagedDesktop`, `NativeDesktop` and **`Universal` (UWP)**. It also has `VC.Tools.x86.x64`, `VC.ATL` and `Windows11SDK.26100`. **`Microsoft.VisualStudio.Component.VC.ATLMFC` is NOT installed.** `atlmfc\include\atlbase.h` exists, but `afxwin.h` does not, so ATL works and MFC does not. VS 2022 BuildTools (MSVC 14.44) has neither ATL nor MFC. — local probe
- The UWP XAML compiler targets are present at `...\18\Community\MSBuild\Microsoft\WindowsXaml\v18.0\Microsoft.Windows.UI.Xaml.CSharp.Targets` (also CPP and VB). `makeappx.exe` is present in Windows Kits 10.0.26100. Developer Mode is ON (`AllowDevelopmentWithoutDevLicense=1`). — local probe
- **Windows App Runtime** framework packages installed: 1.1, 1.4–1.8 and **2** (plus CBS 1.6 and CBS 2). So a framework-dependent WinUI 3 app built against WinAppSDK 1.8 or 2.x would find its runtime. — local probe
- **NuGet cache** (`%USERPROFILE%\.nuget\packages`): no `microsoft.windowsappsdk`, no `microsoft.windows.sdk.buildtools(.winapp)`, no WinUI templates package. `microsoft.web.webview2 1.0.4370.26` is present. — local probe
- **MAUI**: the offline feed `C:\Program Files\dotnet\library-packs` has `Microsoft.Maui.Controls/Core/Essentials/Graphics/Resizetizer 10.0.20.nupkg` and `Microsoft.Maui.Graphics.Win2D.WinUI.Desktop.10.0.20.nupkg`. Packs include `Microsoft.Maui.Sdk 10.0.20, 9.0.120`. `Microsoft.WindowsAppSDK` (a transitive MAUI-Windows dependency) is NOT available offline, so the first MAUI Windows build still needs nuget.org. — local probe
- **.NET Framework**: registry `Release=534296`, which is above 533320, so 4.8.1 or later is installed. Targeting packs v4.0–v4.8 and v4.X are present in `C:\Program Files (x86)\Reference Assemblies\Microsoft\Framework\.NETFramework`. **There is no v4.8.1 targeting pack.** The legacy `C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe` is "Visual C# Compiler version 14.8.10001.0" (C# 5 only). — local probe
- **Office**: `C:\Program Files\Microsoft Office\root\Office16\EXCEL.EXE` is version 16.0.20625.20174 (Microsoft 365 Click-to-Run). `MSACCESS.EXE` is absent. — local probe
- The VB6 runtime `C:\Windows\SysWOW64\msvbvm60.dll` is present (it ships in the OS). Windows Terminal is 1.25.3131.0. — local probe
- `dotnet new list --tag WinUI` shows only MAUI item templates. No `winui` app template is installed. — local probe

### Inferences
- Order of prototypes by setup cost: (1) zero-install: WinForms netfx 4.8, WPF+WindowsFormsHost/ElementHost, WPF 10k-row DataGrid, Win32 owner-data ListView, ATL dialog, UIPI/elevated twins, Excel COM + VBA UserForm, console/conhost; (2) a network restore only: WinUI 3, MAUI-Windows, UWP on .NET 9+ (needs the `Microsoft.NETCore.UniversalWindowsPlatform`/ILCompiler packages, also absent from the cache); (3) an extra install: MFC/Feature Pack (VS component), Access forms (Access Runtime), VB6 (no legal free IDE; twinBASIC instead).

### Gaps
- Not checked: whether the VS 18 "Universal" workload also installed the UWP project templates (no `ProjectTemplates\*UWP*` folder was found under `Common7\IDE`; templates may now come from NuGet or another location).

---

## Q1. WinUI 3 / Windows App SDK (packaged vs unpackaged)

### Takeaway
WinUI 3 is now scaffolded from the CLI with official `dotnet new` templates (May 2026). These templates are packaged by default and launch through a loose-layout MSIX registration with AUMID activation. For winrpa, test both a packaged build (launched by AUMID; the PID differs from the one you started) and an unpackaged self-contained build (a plain exe). The UIA traps are: an in-window ContentDialog (not a top-level window), Pane-wrapped content, `NavigationViewItem` exposed as ListItem with no AutomationId unless one is set, and cold-start delays.

### Cited Findings
- **Templates**: install with `dotnet new install Microsoft.WindowsAppSDK.WinUI.CSharp.Templates`, then `dotnet new list winui`, then `dotnet new winui-navview -n MyApp`, `cd MyApp`, `dotnet run`. Short names: `winui` (blank, modern title bar), `winui-navview`, `winui-tabview`, `winui-mvvm`, item template `winui-dialog` (ContentDialog). The blog post is dated May 12, 2026; the templates are open source and "in preview". Visual Studio is not required, and VS support for the templates is "coming later". — [Microsoft ifdef-windows blog, "Introducing dotnet new templates for WinUI"](https://devblogs.microsoft.com/ifdef-windows/introducing-dotnet-new-templates-for-winui/)
- The templates are packaged by default. They reference `Microsoft.Windows.SDK.BuildTools.WinApp`, so apps build with package identity. On `dotnet run`, the WinApp CLI "registers a loose-layout package and launches the app". — [same blog](https://devblogs.microsoft.com/ifdef-windows/introducing-dotnet-new-templates-for-winui/)
- The NuGet listing says `dotnet run` gives the app package identity and launches it via AUMID activation. TFMs are net8.0, net9.0 and net10.0; the default is net10.0. The package version seen is 0.0.5-alpha. — [NuGet: Microsoft.WindowsAppSDK.WinUI.CSharp.Templates](https://www.nuget.org/packages/Microsoft.WindowsAppSDK.WinUI.CSharp.Templates)
- WinApp CLI 0.6 added `winapp new`, which scaffolds a WinUI 3 app from the same templates. — [ifdef-windows category: Windows App Development CLI](https://devblogs.microsoft.com/ifdef-windows/category/windows-app-development-cli/)
- **WinApp CLI** (June 29, 2026) is installed with `winget install Microsoft.winappcli --source winget`. Commands: `winapp init . --use-defaults`, `winapp pack` (signed MSIX), `winapp cert generate` / `winapp cert install`, `winapp unregister`, and `winapp manifest add-alias`. It gives package identity to "any .NET desktop framework", including WPF and console. Setting `<WindowsPackageType>None</WindowsPackageType>` disables packaged run. — [.NET Blog, "Packaging .NET apps with WinApp"](https://devblogs.microsoft.com/dotnet/packaging-dotnet-apps-winapp/)
- **Unpackaged**: set `WindowsPackageType=None`. `WindowsAppSDKSelfContained=true` bundles the runtime into the output folder. The build errors if `EnableMsixTooling`, `WindowsPackageType=None` or `IncludeAllContentForSelfExtract` are missing for some publish modes. For unpackaged apps the auto-initializer locates and loads a suitable Windows App SDK. — [Microsoft Learn: Create an unpackaged WinUI app](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/unpackage-winui-app); [Project properties](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/project-properties)
- Doc revisions disagree on whether a self-contained unpackaged WinUI 3 app can use `PublishSingleFile` (one revision says yes from WinAppSDK 1.5, another says no). — [Microsoft Learn self-contained deploy guide](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/self-contained-deploy/deploy-self-contained-apps)
- A forum fix for a "Microsoft.ui.xaml.dll access denied" crash in unpackaged builds was setting `WindowsAppSDKSelfContained=true`. — [Microsoft Q&A](https://learn.microsoft.com/en-us/answers/questions/1082853/unable-to-load-dll-microsoft-ui-xaml-dll-or-one-of)
- **UIA traits** (from a FlaUI-derived tool's WinUI 3 guide):
  - ContentDialog "appears inside the app's existing window, not as a separate top-level window". It appears as a Pane with a Window ancestor.
  - Content is wrapped in nested Pane layers (XAML Islands host, then dialog host or page frame, then page root).
  - Layout containers appear as `Pane`.
  - `NavigationViewItem` maps to `ListItem`, `ProgressRing` to an indeterminate `ProgressBar`, `InfoBar` to `StatusBar`, and `ScrollViewer` to `Pane`.
  - Without `AutomationProperties.AutomationId`, items are findable only by visible text.
  - Packaged apps are launched by AUMID (`Get-StartApps` gives the AppId); unpackaged ones by exe path. Self-contained apps need a WorkingDirectory.
  - "MSIX-packaged apps may take several seconds to start up on cold launch."

  — [Flawright WinUI 3 guide](https://jerrettdavis.github.io/Flawright/guides/winui3.html)
- ContentDialog requires `XamlRoot` to be set before `ShowAsync`, or it throws. — [Microsoft Learn dialogs](https://learn.microsoft.com/windows/apps/develop/ui/controls/dialogs-and-flyouts/dialogs)
- FlaUI issue reports: FlaUI's inspector did not see children of a custom content element that Inspect.exe saw, and FlaUI did not return all descendants visible in Inspect.exe. These are relevant to WinUI 3's composition islands. — [FlaUI #614](https://www.github.com/FlaUI/FlaUI/issues/614); [FlaUI #585](https://www.github.com/FlaUI/FlaUI/issues/585)
- TestComplete 14.72 users reported that it did not recognise WinUI 3 objects. — [SmartBear community](https://community.smartbear.com/discussions/testcomplete-questions/testcomplete14-72-is-not-recognizing-winui-3-objects/261627)

### Inferences
- **Build recipe (this machine, needs network once):**
  1. `dotnet new install Microsoft.WindowsAppSDK.WinUI.CSharp.Templates`
  2. `dotnet new winui-navview -n CardioSysWinUI`
  3. Add XAML pages: Login, Search, Record (TabView), and a `winui-dialog` ContentDialog for the warnings.
  4. Packaged run: `dotnet run`. Developer Mode is already on, which loose-layout registration normally requires (background knowledge: `Add-AppxPackage -Register` needs Developer Mode).
  5. Unpackaged twin: `dotnet publish -c Release -r win-x64 -p:WindowsPackageType=None -p:WindowsAppSDKSelfContained=true -p:SelfContained=true`.
- Save As in WinUI 3 has no XAML dialog. It uses `Windows.Storage.Pickers.FileSavePicker` (initialised with the window HWND), which shows the classic shell common file dialog (background knowledge). The export step therefore exercises the same `#32770`/IFileDialog surface as Win32. A newer `Microsoft.Windows.Storage.Pickers` API in WinAppSDK 1.8+ is reported to work with elevated/unpackaged apps (background knowledge, not re-verified).
- Window classes to expect (background knowledge, matching the earlier winrpa research): top-level `WinUIDesktopWin32WindowClass`; content child `Microsoft.UI.Content.DesktopChildSiteBridge`; flyouts/menus/ComboBox dropdowns in separate `PopupHost`-style windows owned by the main window, while ContentDialog stays in-window. Stress cases for winrpa:
  - (a) PostMessage clicks do nothing on DComp-rendered content, because there are no child HWNDs per control;
  - (b) the ComboBox dropdown lives in a different top-level UIA subtree, so a window-scoped search misses it;
  - (c) a packaged launch returns a different PID if launched via AUMID;
  - (d) the TabView tear-out creates a new top-level window.
- **Extra software**: none paid. You need nuget.org access for `Microsoft.WindowsAppSDK` (several hundred MB of packages; exact size not found) and optionally WinApp CLI via winget (free, MIT-style open source; licence not verified).

### Gaps
- I could not confirm which Windows App SDK version (1.8 vs 2.x) the 0.0.5-alpha templates target. The Windows App Runtime 2 is installed locally, so 2.x exists, but I found no release note in this session.
- I could not find a primary source documenting WinUI 3 popup window class names (`PopupHost`) or a microsoft-ui-xaml issue about UIA and popups. These rely on earlier winrpa research and background knowledge.

---

## Q2. UWP and ApplicationFrameHost-hosted apps

### Takeaway
UWP is still buildable, and C# UWP on modern .NET (9/10, Native AOT) is now GA and the default C# UWP project type in Visual Studio 2026. It needs VS's UWP tools component, which IS installed here (VS 18 `Workload.Universal`). Its key automation trait is that the visible top-level window belongs to `ApplicationFrameHost.exe`, while the app's `Windows.UI.Core.CoreWindow` belongs to the real app process. PID-based window matching therefore fails, and launch must go through AUMID.

### Cited Findings
- UWP support for modern .NET went from preview (Sept 11, 2024, .NET 9 + Native AOT) to generally available. Microsoft Learn says it "is the default project type for C# UWP apps in Visual Studio 2026". VS 2022 has templates for UWP apps, class libraries and WinRT components on .NET 9. Requirements: the "Windows application development" workload with the UWP tools component, and Windows SDK 10.0.26100.0 or later. Choosing "UWP Blank App (.NET Native)" targets the old .NET Native instead. — [Microsoft Learn: Modernize UWP apps with .NET](https://learn.microsoft.com/windows/uwp/dotnet-native/modernize-uwp-apps-with-dotnet); [ifdef-windows blog Sept 2024](https://devblogs.microsoft.com/ifdef-windows/preview-uwp-support-for-dotnet-9-native-aot/)
- Microsoft says the .NET 9 support "does not introduce any new features for UWP"; WinUI 3 migration is urged. — [Visual Studio Magazine, 2024-09-11](https://visualstudiomagazine.com/articles/2024/09/11/microsofts-stalled-uwp-project-supports-net-9-as-winui-3-migration-urged.aspx)
- "UWP Applications do not have UIAccess as an available option." — [Microsoft Learn: UIA security overview](https://learn.microsoft.com/windows/win32/winauto/uiauto-securityoverview)
- UWP windows are reported under process "ApplicationFrameHost", and the main window class is `Windows.UI.Core.CoreWindow`. Child elements of the CoreWindow are reported as hard to reach in TestComplete. — [SmartBear community, "Windows 10 apps"](https://community.smartbear.com/t5/TestComplete-Questions/Windows-10-apps/m-p/214419)
- FlaUI: launching Store Notepad returns the wrong process ID. — [FlaUI #610](https://www.github.com/FlaUI/FlaUI/issues/610)
- There is a race between getting the PID from `IApplicationActivationManager::ActivateApplication` and calling `OpenProcess`. — [Microsoft Q&A](https://learn.microsoft.com/en-us/answers/questions/942879/iapplicationactivationmanager-race-condition)
- What ApplicationFrameHost is (shell frame host for UWP windows). — [Microsoft Q&A](https://learn.microsoft.com/en-us/answers/questions/900062/what-is-applicationframehost)
- Packaged and Store apps are launched by AUMID, and the tool "handles [ApplicationFrameHost] transparently for packaged apps launched by AUMID". — [Flawright UWP/Store apps guide](https://jerrettdavis.github.io/Flawright/guides/uwp-store-apps.html)

### Inferences
- **Build recipe (offline, except NuGet for the .NET 9/10 UWP packages):** UWP has no `dotnet new` template. Either create a project once in the VS 18 IDE (template "UWP Blank App", not ".NET Native") and then build headless with `"C:\Program Files\Microsoft Visual Studio\18\Community\MSBuild\Current\Bin\amd64\MSBuild.exe" CardioSysUwp.csproj -p:Configuration=Release -p:Platform=x64 -restore`, or hand-write a minimal csproj/appxmanifest. Deploy loose with `Add-AppxPackage -Register bin\x64\Release\...\AppxManifest.xml` (Developer Mode is on). Launch with `explorer.exe shell:AppsFolder\<PFN>!App`, or by AUMID through `IApplicationActivationManager`.
- An older alternative with no new NuGet: C++/WinRT or C++/CX UWP. That also needs the CppWinRT NuGet, so it is not fully offline either.
- **winrpa stress cases:**
  - (1) Window-by-PID lookup fails; match the ApplicationFrameWindow by title, then descend to the CoreWindow child with the real PID.
  - (2) Minimised or suspended UWP apps: the CoreWindow is detached from the frame and UIA returns an empty frame (background knowledge).
  - (3) SendInput works at medium IL; PostMessage to CoreWindow does not drive XAML controls.
  - (4) `FileSavePicker` runs out-of-process (picker host), so the Save As dialog belongs to another PID (background knowledge).
- Real-world presence: in-box apps (Settings, Calculator historically, Photos legacy), kiosk/line-of-business apps from 2016–2020, and some hospital bedside or tablet apps. New development is rare.

### Gaps
- I did not verify the exact UWP-on-.NET-10 csproj shape (properties like `UseUwp`, `UseUwpTools`) from a primary source this session.
- I did not confirm whether the VS 18 UWP templates are installed on disk.

---

## Q3. .NET MAUI on Windows

### Takeaway
MAUI on Windows is a WinUI 3 app underneath (same `WinUIDesktopWin32WindowClass` host, same DComp rendering, same popup/ContentDialog behaviour), plus MAUI's own mapping of `AutomationId`, and Shell/flyout/navigation-page structures. It is buildable here from the CLI, but the first restore needs nuget.org for `Microsoft.WindowsAppSDK` and Win2D. Testing it mostly duplicates WinUI 3. It is worth testing only if winrpa wants to verify `AutomationId` propagation and MAUI's `DisplayAlert`/`DisplayActionSheet` dialogs.

### Cited Findings
- Unpackaged publish from the CLI: `dotnet publish -f net10.0-windows10.0.19041.0 -c Release -p:RuntimeIdentifierOverride=win-x64 -p:WindowsPackageType=None`, run against the MAUI project rather than the solution. The exe lands under `bin\Release\<tfm>\<rid>\` and can be started directly. — [Microsoft Learn: Publish an unpackaged .NET MAUI app for Windows with the CLI](https://learn.microsoft.com/en-us/dotnet/maui/windows/deployment/publish-unpackaged-cli)
- You can also set `<WindowsPackageType>None</WindowsPackageType>` in the csproj; VS does this when converting to unpackaged. — [same](https://learn.microsoft.com/en-us/dotnet/maui/windows/deployment/publish-unpackaged-cli)
- WinApp CLI `winapp run` builds and runs like `dotnet run` and accepts `-p WindowsPackageType=None`. — [.NET Blog June 29, 2026](https://devblogs.microsoft.com/dotnet/packaging-dotnet-apps-winapp/)
- An older issue: an unpackaged MAUI build would not start (access error). — [dotnet/maui #8186](https://github.com/dotnet/maui/issues/8186)
- Locally: the `maui`, `maui-blazor` and `maui-blazor-web` templates are installed, the MAUI 10.0.20 nupkgs are in the dotnet offline feed, and `Microsoft.WindowsAppSDK` is not cached. — local probe

### Inferences
- **Build recipe:**
  1. `dotnet new maui -n CardioSysMaui`
  2. Edit the csproj to keep only `<TargetFrameworks>net10.0-windows10.0.19041.0</TargetFrameworks>` (avoids the Android/iOS SDK requirements) and add `<WindowsPackageType>None</WindowsPackageType>`.
  3. `dotnet build -f net10.0-windows10.0.19041.0`
  4. Run `bin\Debug\net10.0-windows10.0.19041.0\win-x64\CardioSysMaui.exe`.
- The `maui-blazor` variant is a MAUI app hosting a WebView2 BlazorWebView. It is a cheap way to test winrpa's CDP path inside a WinUI 3 host, which differs from the already-tested WinForms + WebView2 host. CDP access requires `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=...` (background knowledge).
- **MAUI-specific stress cases:**
  - `DisplayAlert` renders as a WinUI ContentDialog inside the window, not a `#32770`.
  - Shell flyout menu items.
  - `CollectionView` virtualization (backed by WinUI ItemsRepeater/ListView).
  - `AutomationId` becomes the UIA AutomationId (background knowledge).
- Hospital relevance is low today; MAUI is used for cross-platform tablet/clinician apps.

### Gaps
- I did not verify whether `dotnet build -t:Run` works for unpackaged MAUI on net10.0 (no source found).
- I found no source on MAUI-specific UIA defects in 2026.

---

## Q4. WinForms on .NET Framework 4.8 (vs the tested .NET 10 build)

### Takeaway
This is the most hospital-relevant untested target. A huge installed base of LOB, LIS/RIS and device-vendor tools is WinForms on .NET Framework 4.x. Before 4.8.1, WinForms lacked many UIA patterns: TextPattern, DateTimePicker ExpandCollapse and MonthCalendar items. DataGridView reaches UIA largely through the MSAA (LegacyIAccessible) bridge. Behaviour also depends on the app's target framework through AppContext accessibility switches. It can be built fully offline here.

### Cited Findings
- **Accessibility switches** are version-specific `AppContextSwitchOverrides`:
  - 4.7.1: `Switch.UseLegacyAccessibilityFeatures`
  - 4.7.2: `.2`
  - 4.8: `.3`
  - August 2020 4.8 CU (KB4569746): `.4`
  - 4.8.1: `.5`

  New features are on by default for apps targeting 4.7.1 or later. Apps targeting older frameworks get legacy behaviour unless they set the switches to `false` in app.config. — [Microsoft Learn: What's new in accessibility in .NET Framework](https://learn.microsoft.com/en-us/dotnet/framework/whats-new/whats-new-in-accessibility)
- "Prior to .NET Framework 4.8.1, Windows Forms was missing support for a range of UIA patterns". 4.8.1 added:
  - DateTimePicker ExpandCollapse;
  - UIA support for MonthCalendar dates;
  - TextPattern for TextBox, MaskedTextBox, the PropertyGrid edit control, DataGridViewTextBoxCell, ToolStripTextBox and DomainUpDown;
  - DataGridView fixes: empty grid focusable, hidden columns no longer counted, ControlType for custom cells.

  — [same](https://learn.microsoft.com/en-us/dotnet/framework/whats-new/whats-new-in-accessibility)
- 4.8 added UIA LiveRegions for Label and StatusStrip, and UIA Notification events. The August 2020 CU fixed the announced expand/collapse state of DataGridView combo-box cells. — [same](https://learn.microsoft.com/en-us/dotnet/framework/whats-new/whats-new-in-accessibility)
- DataGridView is among the controls "exposed to Microsoft UI Automation only through their support for Microsoft Active Accessibility. Some functionality may not be available." — [Microsoft Learn: UI Automation support for standard controls](https://learn.microsoft.com/en-gb/Dotnet/framework/ui-automation/ui-automation-support-for-standard-controls)
- Modern WinForms (.NET) changed the DataGridView table control type and corrected accessible Bounds for columns, rows, cells and headers. — [Microsoft Learn: Windows Forms accessibility improvements](https://learn.microsoft.com/en-us/dotnet/desktop/winforms/windows-forms-accessibility-improvements)
- In .NET, DataGridView accessible objects were reported to stay in memory after inspection with Accessibility Insights/Inspect. — [dotnet/winforms #10443](https://github.com/dotnet/winforms/issues/10443)
- Locally: the v4.8 targeting pack is present; there is no 4.8.1 pack; the runtime is 4.8.1 or later. — local probe

### Inferences
- **Build recipes (offline):**
  - (a) **SDK-style** (preferred). Use `<TargetFramework>net48</TargetFramework><UseWindowsForms>true</UseWindowsForms><OutputType>WinExe</OutputType>` and run `dotnet build`. It should resolve the installed v4.8 reference assemblies, so the `Microsoft.NETFramework.ReferenceAssemblies` NuGet is not needed (background knowledge; verify on first build).
  - (b) **Legacy csc.exe**: `C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe /t:winexe /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.Data.dll CardioSys.cs`. This compiler is C# 5 only, so no string interpolation, `?.` or `nameof`. The output lacks a `TargetFrameworkAttribute`, and AppContext quirks then likely default to legacy accessibility (background knowledge, verify). Add `[assembly: System.Runtime.Versioning.TargetFramework(".NETFramework,Version=v4.8")]` or an app.config with the switches to control it.
- **Make three variants** to stress winrpa:
  - (1) targets 4.8 (default switches);
  - (2) targets 4.8 with `Switch.UseLegacyAccessibilityFeatures*=true` in app.config, approximating a 2015-era app;
  - (3) the .NET 10 build already tested.

  Compare per variant:
  - DataGridView cell Name/Value: a ValuePattern on the cell vs LegacyIAccessible.Value only;
  - row discovery past the visible area: DataGridView exposes all rows as MSAA children, but off-screen cells have no meaningful bounds;
  - editing cells through the in-place TextBox, which appears only after BeginEdit;
  - ComboBox cell dropdown;
  - DateTimePicker (no ExpandCollapse pre-4.8.1 targeting);
  - MaskedTextBox value set (no TextPattern; ValuePattern.SetValue may bypass the mask).
- Because the machine has no 4.8.1 targeting pack, a "4.8.1-targeted" variant needs the 4.8.1 Developer Pack (free, Microsoft; size not checked) or the `Microsoft.NETFramework.ReferenceAssemblies.net481` NuGet.

### Gaps
- No primary source documents exactly what UIA exposes for DataGridView cells on 4.8 (ValuePattern vs LegacyIAccessible only); it needs empirical Inspect/Accessibility Insights testing.
- I did not verify the TargetFrameworkAttribute-less quirk default.

---

## Q5. WPF virtualized DataGrid (10k+ rows), WindowsFormsHost and ElementHost

### Takeaway
A virtualized WPF DataGrid exposes only realized rows. A full-tree search for "row 7,342" fails unless the client uses `ItemContainerPattern.FindItemByProperty`, then `VirtualizedItemPattern.Realize`, then `ScrollItemPattern.ScrollIntoView`. Placeholders go stale if the viewport changes. Mixed hosting creates HWND seams: WinForms controls inside WPF appear under a `WindowsFormsHost` HWND whose children come from a different provider (MSAA/Win32 proxy), and the reverse (WPF inside WinForms via ElementHost) puts a WPF HwndSource inside a WinForms tree. Both build offline.

### Cited Findings
- "Only realized items are fully available as Microsoft UI Automation elements"; virtualized items do not exist in the tree. The documented approach is to find the item through the container's ItemContainer pattern, then call `Realize` on its VirtualizedItem pattern. "A client should not rely on the item scrolling into view"; use `ScrollItemPattern::ScrollIntoView`. A placeholder "can be invalidated if FindItemByProperty is called again or if the viewport changes". — [Microsoft Learn: How to retrieve a virtualized item](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-howto-retrieve-virtualized-item); [Working with virtualized items](https://learn.microsoft.com/pl-pl/windows/win32/winauto/uiauto-workingwithvirtualizeditems)
- WPF added ItemContainerPattern in .NET 4 so that searching "the whole tree irrespective of it being virtualized" is possible. — [Microsoft archive blog: New WPF features, UIA virtualization](https://learn.microsoft.com/en-us/archive/blogs/llobo/new-wpf-features-uia-virtualization)
- For DataItem-based grids, "a UI Automation client cannot use the UI Automation query feature to search the contents of the full tree". — [Microsoft Learn: DataItem control type](https://learn.microsoft.com/en-ie/Windows/Win32/winauto/uiauto-supportdataitemcontroltype)
- WPF on .NET 8 renders controls in the automation tree differently from earlier versions (a ControlViewWalker sample is in the issue). — [dotnet/wpf #8679](https://github.com/dotnet/wpf/issues/8679)
- Telerik KB notes a common .NET 8 AutomationPeers issue for WPF controls. — [Telerik KB](https://www.telerik.com/products/wpf/documentation/knowledge-base/kb-common-net8-automationpeers-issue)
- A UIA client and Inspect.exe both lost WPF elements after nested lists were expanded or filtered; only an app restart helped. — [Microsoft Q&A](https://learn.microsoft.com/en-us/answers/questions/2116777/ui-automation-client-doesnt-see-all-dynamic-elemen)
- 4.8: WPF no longer includes Collapsed/Hidden elements in the Control View. — [Microsoft Learn: what's new in accessibility](https://learn.microsoft.com/en-us/dotnet/framework/whats-new/whats-new-in-accessibility)
- A TestComplete user found a TextBox in a WPF `WindowsFormsHost` workable, but a hosted ComboBox "very painful to automate". — [SmartBear community](https://community.smartbear.com/t5/TestComplete-Questions/Automate-Windows-Forms-controls-in-WPF-FormsHost/m-p/146905)
- Microsoft's interop troubleshooting topic (focus, z-order, layout and message-loop issues in hybrid apps). — [Troubleshooting Hybrid Applications](https://learn.microsoft.com/en-us/previous-versions/dotnet/netframework-4.0/aa970911(v=vs.100)); [Gotchas for WinForms/WPF interop](https://learn.microsoft.com/en-us/archive/blogs/scoberry/gotchas-for-working-with-windows-formswpf-interop)
- A ToolStripControlHost subclass produced a UIA tree inconsistency ("parent of one of the descendants exists but the descendant is not the child of the parent"). — [TestStack.White group](https://groups.google.com/g/teststack_white/c/TpmsyFSCe0Q)

### Inferences
- **Build recipes (offline, .NET 10 SDK already present):**
  - **Virtualized grid**: `dotnet new wpf -n VGrid`. Bind a `DataGrid` to 20,000 `Procedure` objects, with `EnableRowVirtualization=True`, `VirtualizationMode=Recycling` and `ScrollUnit=Pixel`. Add a variant with `VirtualizingPanel.IsVirtualizingWhenGrouping=True` plus grouping, and a variant with virtualization off as a control. Test cases:
    - (1) find a row by procedure number without scrolling, via ItemContainer, Realize and ScrollIntoView;
    - (2) recycling: after scrolling, a held element reference now shows a different row's data (stale identity), a key winrpa caching hazard;
    - (3) cell edit mode creates a TextBox only after F2 or a double-click;
    - (4) sort or filter invalidates realized placeholders.
  - **WPF hosting WinForms**: `dotnet new wpf` with `<UseWindowsForms>true</UseWindowsForms>`. Add `<WindowsFormsHost><wf:DataGridView/></WindowsFormsHost>`, then put a WinForms ComboBox and DateTimePicker in the host.
  - **WinForms hosting WPF**: `dotnet new winforms` with `<UseWPF>true</UseWPF>`. Add `new ElementHost { Child = new WpfUserControl() }`, containing a WPF DataGrid and a WPF Popup.
  - Build each also as `net48` for the netfx-era behaviour.
- **Expected seams** (background knowledge):
  - Focus and keyboard routing at the boundary: Tab may not cross into the host.
  - WPF Popups/ContextMenus inside an ElementHost open as separate top-level `HwndWrapper` windows.
  - DPI scaling mismatch between the WinForms and WPF parts when PerMonitorV2 is not consistent: bounding rectangles are off, so coordinate clicks miss.

### Gaps
- No primary source describes exactly how `WindowsFormsHost` children appear in the UIA tree (whether they are reparented under the host's AutomationPeer or appear as a separate HWND subtree); this needs an empirical check.
- I found no FlaUI-specific documentation for Realize on WPF DataGrid.

---

## Q6. MFC / ATL dialogs, Feature Pack (ribbon, owner-drawn) and classic Win32 owner-draw / owner-data ListView

### Takeaway
MFC remains common in older medical-device consoles, imaging workstations and vendor configuration tools. Standard MFC dialogs are ordinary Win32 controls (proxied fine), but the MFC Feature Pack (`CMFCRibbonBar`, `CMFCToolBar`, `CMFCPropertyGrid`, owner-drawn buttons) draws many items inside a single HWND with weak or partial MSAA. The bigger general hazard is that MSAA does not expose list-view item text supplied by callback, which `LVS_OWNERDATA` virtual lists and `LPSTR_TEXTCALLBACK` items rely on. Building MFC needs the ATLMFC VS component (not installed); ATL and raw Win32 build now.

### Cited Findings
- List-view MSAA:
  - item Name is the item text;
  - Description is the text of the second and later columns, comma-separated;
  - DefaultAction is "Double Click";
  - "Microsoft Active Accessibility does not expose list-view item text in applications that use a callback function to add the text to the item";
  - clipped items do not get STATE_SYSTEM_INVISIBLE;
  - `accNavigate` cannot reach the Details-view header;
  - `accHitTest` on Details-view item rectangles can fail because hit-testing is pixel-based.

  — [Microsoft Learn: List-View Control (MSAA UI Element Reference)](https://learn.microsoft.com/en-us/windows/win32/winauto/list-view-control)
- Owner-drawn list boxes are exposed only if created with `LBS_HASSTRINGS` and given text via `LB_ADDSTRING`. — [Microsoft Learn: Exposing owner-drawn list box items](https://learn.microsoft.com/en-us/windows/win32/winauto/exposing-owner-drawn-list-box-items)
- IAccessibleEx lets MSAA-based custom controls add UIA properties and patterns. — [Microsoft Learn (archived): Using IAccessibleEx](https://learn.microsoft.com/en-us/previous-versions/msdn10/cc307850(v=msdn.10))
- The MFC/ATL component ID is `Microsoft.VisualStudio.Component.VC.ATLMFC`, added with `vs_buildtools.exe` or `vs_installer.exe modify --add Microsoft.VisualStudio.Component.VC.ATLMFC`. — [Microsoft Learn: workload/component IDs for Build Tools](https://learn.microsoft.com/en-us/visualstudio/install/workload-component-id-vs-build-tools); [Microsoft Learn: acquire MSVC](https://learn.microsoft.com/cpp/overview/acquire-msvc); [VS command-line parameters](https://learn.microsoft.com/en-us/visualstudio/install/use-command-line-parameters-to-install-visual-studio)
- Locally: ATL headers are present in VS 18 MSVC 14.51; MFC headers are absent. — local probe

### Inferences
- **Build recipes:**
  - **Owner-data ListView (offline now)**: a plain Win32 C++ app built with `cl /EHsc lv.cpp user32.lib comctl32.lib` from a VS 18 x64 Developer prompt. Create a `WC_LISTVIEW` with `LVS_REPORT | LVS_OWNERDATA`, `ListView_SetItemCountEx(hwnd, 50000, ...)` and an `LVN_GETDISPINFO` handler. Add `NM_CUSTOMDRAW` or `LVS_OWNERDRAWFIXED` with `WM_DRAWITEM` to paint status icons. This is the "hospital worklist" archetype. Expected winrpa failures:
    - items have empty Name or 50,000 children enumerate slowly;
    - text is only obtainable via `LVM_GETITEMTEXT` cross-process, which needs `VirtualAllocEx` buffer marshalling (not PostMessage);
    - owner-drawn cells show text visually that no API returns, so only OCR works.
  - **ATL dialog (offline now)**: `CDialogImpl` with `CAxWindow` to host an ActiveX control. This covers the ActiveX-in-native-dialog case without MFC.
  - **MFC + Feature Pack (needs install)**: `"C:\Program Files (x86)\Microsoft Visual Studio\Installer\setup.exe" modify --installPath "C:\Program Files\Microsoft Visual Studio\18\Community" --add Microsoft.VisualStudio.Component.VC.ATLMFC` (free under VS Community; size not found, typically a few hundred MB). Then compile a dialog-based app with `cl /D_AFXDLL /MD app.cpp` (resources via `rc.exe`). Use `CMFCRibbonBar` from a ribbon XML resource, a `CMFCPropertyGridCtrl` and a `CMFCButton` (owner-draw). Expected failures:
    - ribbon buttons are not child HWNDs; MSAA exposure is partial;
    - `CMFCPropertyGridCtrl` in-place edits appear only when active;
    - owner-draw `CMFCButton` may lack BM_CLICK semantics expected by PostMessage.
- Note for licensing: VS Community has the usual licence limits for organisational use (enterprise use restricted). For hospital IT teams this may mean using Build Tools under an existing VS subscription (background knowledge; check the current licence).

### Gaps
- I did not find authoritative documentation of `CMFCRibbonBar` MSAA/UIA coverage, or of the ATLMFC component's download size.

---

## Q7. ActiveX/COM controls hosted in a form (AxHost) and VB6 runtime apps

### Takeaway
VB6 apps still run on Windows 11. The VB6 runtime ships in the OS and is supported for the Windows lifetime, but the VB6 IDE is unsupported and not legally downloadable for free. To produce a VB6-style test app, use twinBASIC Community Edition (free, commercial use allowed), which imports VB6 forms and compiles 32/64-bit. ActiveX hosting can be tested without VB6 via WinForms AxHost (aximp-generated wrappers) or ATL `CAxWindow`. MSComctlLib OCXs are 32-bit only.

### Cited Findings
- VB6 support statement: "VB6 runtime files in the OS" and "runtime extended files" are Supported on Windows 11; the VB6 IDE is "Not Supported". Support covers serious regressions and critical security issues for the Windows lifecycle. — [Microsoft: Support Statement for Visual Basic 6.0 on Windows](https://learn.microsoft.com/en-us/previous-versions/visualstudio/visual-basic-6/visual-basic-6-support-policy)
- A Microsoft Q&A answer says the VB6 IDE has not been supported "in 16 years". Community guides exist for running the IDE on Windows 11 without a VM. These are unofficial, and the IDE needs original media. — [Microsoft Q&A](https://learn.microsoft.com/en-us/answers/questions/1695172/how-install-visual-basic-6-on-os-windows-11); [DEV Community guide](https://dev.to/milos74/bringing-vb6-back-to-life-run-the-classic-ide-on-windows-1011-no-vm-needed-3mm8)
- twinBASIC Community Edition is free (32- and 64-bit), and "explicitly allows for use in commercial projects". A "Personal" tier now sits between Community and paid Professional (June 30, 2026 update). In January 2026 twinBASIC was moving toward subscription licensing. It imports VB6 source and forms, which typically run unmodified in 32-bit compiles. — [nolongerset.com twinBASIC update June 30, 2026](https://nolongerset.com/twinbasic-update-june-30-2026/); [Jan 6, 2026 update](https://nolongerset.com/twinbasic-update-january-6-2026/)
- `aximp.exe` generates a Windows Forms wrapper (subclass of `AxHost`) from an ActiveX type library. Developers rarely use AxHost directly. Member-name clashes get a "Ctl" prefix. — [Microsoft Learn: Aximp.exe](https://learn.microsoft.com/da-dk/dotnet/framework/tools/aximp-exe-windows-forms-activex-control-importer); [AxHost class](https://learn.microsoft.com/dotnet/api/system.windows.forms.axhost)
- AxHost exposes the standard Control accessibility properties (AccessibleName, AccessibleDescription). — [AxHost class docs](https://learn.microsoft.com/nl-be/dotnet/api/system.windows.forms.axhost?view=net-7.0)
- Community answer (Dec 2025): 32-bit OCX controls (MSComctlLib) have no supported path in a 64-bit WinForms app; replace them, or build x86. — [Microsoft Q&A](https://learn.microsoft.com/en-us/answers/a/12451312)
- Locally: `msvbvm60.dll` is present in SysWOW64. — local probe

### Inferences
- **Build recipes:**
  - (a) **ActiveX in WinForms (offline)**: host an in-box ActiveX control so no third-party OCX is needed.
    - Candidates (background knowledge): the WebBrowser/Shell.Explorer control (IE engine, `ieframe.dll`, a common legacy embedded-report surface in hospital apps), Windows Media Player `wmp.dll`, or the Microsoft RichText/InkEdit controls.
    - Generate the wrapper with `aximp C:\Windows\System32\wmp.dll`. Aximp lives in the Windows SDK NETFX tools: `C:\Program Files (x86)\Microsoft SDKs\Windows\v10.0A\bin\NETFX 4.8 Tools\aximp.exe`, if the NETFX tools are installed (not verified locally).
    - Compile `net48` x86.
    - Expected UIA: the AxHost shows as a Pane with the control's own HWND subtree (class e.g. `Shell Embedding` → `Shell DocObject View` → `Internet Explorer_Server` for WebBrowser). Inner content is reachable only through the control's MSAA/UIA (IE's MSHTML UIA) or not at all. CDP does not apply to the IE engine.
  - (b) **VB6-style app via twinBASIC** (free download, needs network): build a VB6 form with an `MSFlexGrid`/`ListView` (MSComctlLib, 32-bit). These OCXs are not in-box on Windows 11 and must be registered with regsvr32 as admin, so prefer twinBASIC's built-in control replacements. VB6 intrinsic controls are windowless (Label, Image, Shape, Line): they have no HWND and only partial MSAA. Labels are invisible to HWND-based search, a key VB6 RPA hazard (background knowledge).
  - (c) **ATL `CAxWindow`** host (offline): the native equivalent of (a).
- Real-world presence: VB6 front-ends persist in pharmacy, lab and billing systems; ActiveX grid and report viewers (Crystal Reports viewer, FlexGrid, Spread) are embedded in many hospital WinForms apps.

### Gaps
- I did not verify whether aximp/tlbimp (the NETFX 4.8 SDK tools) are present locally.
- I found no primary source on UIA exposure of VB6 windowless controls or on twinBASIC's UIA/MSAA output.

---

## Q8. Microsoft Office surfaces: Excel/Word via COM vs UI, VBA UserForms, Access forms

### Takeaway
Excel is installed (M365 16.0.20625), so Excel prototypes are offline:
- COM automation from R/PowerShell (`New-Object -ComObject Excel.Application`): reliable, no UI;
- UI automation of the grid: UIA with Excel's custom properties (CellFormula and others, M365 2102+);
- VBA UserForms: an MSForms 2.0 ActiveX-style surface with weak accessibility.

Access is not installed. The Microsoft 365 Access Runtime is a free download that runs (but cannot design) .accdb forms, so the Access-forms test DB would have to be authored elsewhere or generated through DAO/automation.

### Cited Findings
- Excel provides UIA custom properties on worksheet elements, among them:
  - `AreGridlinesVisible`, `CellFormula`, `CellNumberFormat`;
  - `HasDataValidation`, `DataValidationPrompt`;
  - `TableFullRowCount` / `TableFullColumnCount` (including hidden rows and columns, versus GridPattern's non-hidden counts);
  - `InFilteredRange` and `HasFilterDropdown` (2302+), `IsStaleFormula` (2307+), and `DynamicArraySpilledRows/Columns` and `SpilledFromAnchor` (2405+).

  Requirement: Microsoft 365 Version 2102 (Build 13729). — [Microsoft Learn: Excel custom properties](https://learn.microsoft.com/en-us/office/uia/excel/excelcustomproperties); [Excel custom patterns](https://learn.microsoft.com/en-us/office/uia/excel/excelcustompatterns)
- The Microsoft 365 Access Runtime is a free download (x86 or x64, all languages). The Access 2016 Runtime may be redistributed without buying any product. The runtime runs existing databases but has no design or edit capability. — [Microsoft Support: Download and install Microsoft 365 Access Runtime](https://support.microsoft.com/en-us/office/185c5a32-8ba9-491e-ac76-91cbe3ea09c9); [Microsoft Download Center: Access 2016 Runtime](https://www.microsoft.com/en-us/download/details.aspx?id=50040)
- Virtualized DataItem grids cannot be fully searched with UIA queries. Expect this for Excel's sheet grid, where only visible cells are realized. — [Microsoft Learn DataItem control type](https://learn.microsoft.com/en-ie/Windows/Win32/winauto/uiauto-supportdataitemcontroltype)

### Inferences
- **Build recipes (offline):**
  - (1) **Excel COM**: a PowerShell or R (RDCOMClient, if available) script that opens a CardioSys.xlsx "worklist", filters it, and saves it as PDF via `Workbook.ExportAsFixedFormat(0, path)`. This is a no-UI baseline. Compare it against UI-driving the same workflow:
    - Name Box navigation;
    - Ribbon File > Export through Backstage (a full-window, non-dialog surface);
    - the Save As dialog, which in M365 is the Office-specific "Save this file" mini-dialog before the classic `#32770` (background knowledge).
  - (2) **VBA UserForm**: generate an .xlsm with a UserForm through the VBE object model. This needs "Trust access to the VBA project object model", which is a security setting, so ask the user first. Alternatively, create it once by hand.
    - Expected (background knowledge): the UserForm is a `ThunderDFrame` window; MSForms controls are mostly windowless except when focused; UIA/MSAA exposure is minimal (often just the frame plus a focused edit); labels are invisible to automation.
    - This is a realistic "Excel macro front-end" hazard in hospital admin.
  - (3) **Access forms**: install the free M365 Access Runtime (needs a download, and uninstall or bitness constraints with the existing Click-to-Run Office: background knowledge, verify). Use a pre-authored .accdb containing a continuous form and a datasheet subform. Access form controls are mostly windowless (class `OFormSub`/`OKttbx` appear only for the active control), so expect a near-blank UIA tree beyond the active control (background knowledge).
- **Key winrpa design point**: Office apps are best driven by COM; UI-driving is the fallback. But the Excel grid's UIA with custom properties is good enough for read-only verification.

### Gaps
- I did not find the current Access Runtime download size, or whether it can coexist with this machine's M365 C2R Office of the same bitness.
- I found no primary source on Access form or VBA UserForm UIA exposure.

---

## Q9. Console apps / conhost / Windows Terminal (brief)

### Takeaway
Console UIs are text buffers, not control trees. Under classic conhost, UIA exposes a single text/document element (TextPattern). Under Windows Terminal (1.25.3131 installed), the window is a XAML/DComp host whose terminal content also exposes TextPattern but not per-widget structure. Input should go through SendInput, or `WriteConsoleInput` after `AttachConsole`. Another researcher covers TUIs.

### Cited Findings
- I found no primary source this session (not searched, due to the scope note). Locally, Windows Terminal 1.25.3131.0 is installed. — local probe

### Inferences
- **Prototype**: `dotnet new console` with a menu loop, plus a version that sets `conhost.exe` vs Windows Terminal as the default terminal (Settings > Privacy & security > For developers > Terminal). On Windows 11 the default-terminal setting decides which host a double-clicked exe gets. winrpa must therefore handle both: (a) a `ConsoleWindowClass` HWND owned by conhost.exe, and (b) a `CASCADIA_HOSTING_WINDOW_CLASS` owned by WindowsTerminal.exe, where the console app's PID is not the window's PID (background knowledge).

### Gaps
- Not researched in depth (out of scope).

---

## Q10. Elevated (admin) apps and UIPI: what a medium-integrity client can and cannot do

### Takeaway
A normal (medium-IL) winrpa process cannot drive an elevated app. SendInput into it is silently dropped or fails, PostMessage/SendMessage of most messages is blocked, and UIA access to its UI is refused. The only supported ways in are to run the automation elevated too, or to have a UIAccess=true client. A UIAccess client must be Authenticode-signed, installed under a secure location such as Program Files, and launched by an admin user to reach "high" IL. UIAccess launched by a non-admin gives only "medium+" and still cannot reach elevated UI. This is fully testable offline: run any CardioSys build via "Run as administrator".

### Cited Findings
- "An application that doesn't have UIAccess in the manifest starts with medium IL and cannot access elevated ... process UI."
- "An application that has UIAccess ... launched by a user who is not in the administrators group, starts as 'medium+' IL and cannot access elevated UI."
- "An application has UI Access and is launched by an admin user starts as 'high' IL and can access elevated UI."
- "UIAccess is not enough for a process to move up through the IL boundary." System-IL UI (the UAC secure desktop) is unreachable either way.
- UIAccess requires an Authenticode signature, installation in a secure location (e.g. Program Files), and `uiAccess="true"` in `requestedExecutionLevel`.

  All of the above: — [Microsoft Learn: Security considerations for assistive technologies (updated 2026-02-19)](https://learn.microsoft.com/windows/win32/winauto/uiauto-securityoverview)
- Group policy "User Account Control: Only elevate UIAccess applications that are installed in secure locations" enforces the location check. — [Microsoft Learn policy reference](https://technet.microsoft.com/en-us/library/jj852244.aspx)
- Power Automate Desktop UIPI symptom: "Some simulated input commands were not sent successfully ... Your application can only send commands to applications of the same or lower elevation." Listed causes: locked desktop, open UAC dialog, minimised RDP window, elevated target app, screen saver, Server Manager auto-start, and Windows updates. Fixes include un-elevating the target and using the "Simulate" (pattern-based) action option. — [Microsoft Learn: UIPI issues with UI and browser automation actions (updated 2026-04-08)](https://learn.microsoft.com/en-us/troubleshoot/power-platform/power-automate/desktop-flows/ui-automation/uipi-issues)
- Power Automate offers a "UI Access mode" that runs its UIA component at medium+ to interact with elevated apps. — [Microsoft Learn: Enable UI Access](https://learn.microsoft.com/en-us/power-automate/desktop-flows/how-to/enable-ui-access)
- Conflict: Google Project Zero's Feb 2026 write-up on Windows Administrator Protection describes a UIAccess process started by a limited user running at High IL. This contradicts Microsoft's "medium+" statement and may reflect Administrator Protection (a newer feature) changing the semantics. — [Project Zero, "Windows Administrator Protection" (2026-02)](https://projectzero.google/2026/02/windows-administrator-protection.html), contradicted by [Microsoft Learn UIA security overview](https://learn.microsoft.com/windows/win32/winauto/uiauto-securityoverview)
- A medium-IL process must itself be elevated to send input to an elevated window. — [microsoft.public.platformsdk.security (2007)](https://groups.google.com/g/microsoft.public.platformsdk.security/c/rLOgzLdoJQY)

### Inferences
- **Prototype**: no new app is needed. Add `<requestedExecutionLevel level="requireAdministrator"/>` to an existing CardioSys build's manifest (e.g. a copy of the Win32 C++ or WinForms build), or launch it with `Start-Process -Verb RunAs` (this triggers a UAC prompt the user must approve). Test matrix:
  - (1) winrpa at medium, target elevated: expect `FindWindow`/`EnumWindows` and `GetWindowText` to still work; UIA ElementFromHandle to return a shell proxy at best or fail; SendInput to be blocked (`SendInput` returns the count but the input is discarded, or it returns 0, depending on foreground state); PostMessage(WM_*) to fail with ERROR_ACCESS_DENIED for most messages; CDP to fail unless the debug port was opened by the elevated process (CDP is a TCP socket and so is not subject to UIPI). These expectations are background knowledge, not re-verified.
  - (2) winrpa elevated, target medium: everything works.
  - (3) An elevated Save As dialog, where the dialog runs inside the elevated process.
- winrpa should detect the mismatch up front: compare `GetTokenInformation(TokenIntegrityLevel)` of self and target, and raise a clear error rather than timing out. CDP is a possible way around UIPI for Chromium targets.
- UIAccess is impractical for an R package. It needs code signing, a Program Files install, and an admin launch, and it is meant for assistive technology only. Document it as unsupported.
- Windows 11 Home has standard UAC. Administrator Protection is an Enterprise/Insider-era feature (background knowledge), so the conflicting Project Zero behaviour is unlikely to apply on this machine. Verify with `whoami /groups` and the token IL.

### Gaps
- I did not verify the exact SendInput return behaviour against an elevated foreground window on Windows 11 26300.
- I did not resolve the Administrator Protection vs Microsoft-docs conflict on UIAccess integrity level.
