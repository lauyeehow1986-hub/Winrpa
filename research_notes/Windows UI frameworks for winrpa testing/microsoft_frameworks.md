# Microsoft Windows UI frameworks: UIA exposure and how hard they are to drive with winrpa (as of Dec 2026)

Scope: WinForms (.NET Framework and .NET 8+), WPF, WinUI 3 / Windows App SDK, UWP, .NET MAUI on Windows, MFC (brief), and WebView2 hosted in WinForms/WPF/Win32. The question is which of these winrpa should test next. winrpa is UIA COM client on an MTA thread, plus SendInput, plus CDP for Chromium. It has already been tested against Electron, Win32 C++, Lazarus and Delphi VCL.

Research budget note: about 20 tool calls. Primary Microsoft docs and GitHub issues were used where found. Several widely "known" facts (window class names, the WinForms AutomationId source) could not be sourced in this session. They are listed under Gaps, not stated as facts.

---

## Q1. Which of these frameworks have the most significant UIA gaps or quirks a UIA-based RPA tool must handle? (per-framework notes)

### Takeaway
Ranked by expected friction for winrpa:
1. **WinUI 3 / MAUI-on-Windows.** Popups, menus and flyouts open in separate top-level "PopupHost" windows. ContentDialog is an in-window overlay, not a modal window. Virtualized lists only expose realized items. RichEditBox has no settable Value. MAUI adds AutomationId mapping gaps.
2. **WebView2-hosted UIs.** The web content's UIA tree depends on Chromium accessibility being switched on. CDP is reachable only if the app is launched with an env var or policy, and single-instance apps defeat this.
3. **WPF.** Native UIA is very good, but virtualized DataGrid/ListView rows are absent until realized. Custom controls without AutomationPeers can collapse into opaque panes.
4. **WinForms.** On .NET Framework, many controls including DataGridView are reached through the MSAA bridge. On .NET 8+, Microsoft states UIA providers are implemented for nearly all controls. Third-party suites (DevExpress etc.) are the real risk.
5. **UWP.** Behaves like WinUI for controls, but the ApplicationFrameHost process/PID split and AUMID launch are the main quirks.
6. **MFC.** Expected to behave like raw Win32 (already tested) apart from Feature-Pack custom-drawn controls (unsourced).

### Cited Findings

**Cross-framework, from Microsoft's own 2026 UIA tooling**
- Microsoft's `winapp ui` CLI (Learn page updated 2026-11-09) is UIA-based. It "Works with any Windows app — WPF, WinForms, Win32, Electron, and WinUI 3". Most commands drive apps through UIA patterns without input injection. Click/hover/drag/send-keys inject real input "for controls and scenarios that UIA patterns can't drive" — [Microsoft Learn: winapp CLI UI Automation](https://learn.microsoft.com/en-us/windows/apps/dev-tools/winapp-cli/ui-automation)
- Same doc, framework-support table: WPF = "Full tree / All properties / All patterns". WinForms, Win32 and WinUI 3 = full support. Electron = "Chromium tree / Limited / Varies". Flutter = "Basic / Minimal" — [Microsoft Learn: winapp CLI](https://learn.microsoft.com/en-us/windows/apps/dev-tools/winapp-cli/ui-automation)
- Same doc: "**WinUI 3 `RichEditBox` and WPF `RichTextBox` are exceptions** — they expose only the read-only Text pattern (no settable Value pattern), so they can't be set programmatically by design; use `send-keys`." set-value otherwise falls back to `IAccessible::put_accValue` (LegacyIAccessible) for TextPattern-only edits — [Microsoft Learn: winapp CLI](https://learn.microsoft.com/en-us/windows/apps/dev-tools/winapp-cli/ui-automation)
- Same doc: "WinUI menus, dropdowns, flyouts and tooltips often have their own native window, even when they look like part of the app." The CLI's `list-windows` command lists "all visible windows for an app, including popups and dialogs" — [Microsoft Learn: winapp CLI](https://learn.microsoft.com/en-us/windows/apps/dev-tools/winapp-cli/ui-automation)
- Same doc: AutomationId (`AutomationProperties.AutomationId` in XAML) is the preferred stable selector, and the tool falls back to generated slugs when no unique AutomationId exists. `--at <x,y>` coordinate clicks are the documented route "inside a WebView2 page" — [Microsoft Learn: winapp CLI](https://learn.microsoft.com/en-us/windows/apps/dev-tools/winapp-cli/ui-automation)

**WinForms**
- Microsoft's .NET Framework UIA docs say WinForms controls are exposed to UIA through client-side providers. Some, including **BindingSource, DataGrid and DataGridView**, are "exposed to Microsoft UI Automation only through their support for Microsoft Active Accessibility" (older .NET Framework-era doc) — [Microsoft Learn: UI Automation Support for Standard Controls](https://learn.microsoft.com/en-us/dotnet/framework/ui-automation/ui-automation-support-for-standard-controls)
- WinForms source adds UIA Grid and Table pattern support to DataGridView through `IAccessibleEx` layered on its accessible object (`DataGridViewAccessibleObject.cs`). This was reported via search snippet; the source file was not opened — [search summary referencing dotnet/winforms source](https://github.com/dotnet/winforms/issues/3421)
- .NET Framework 4.8.1 release notes say WinForms "was missing support for a range of UIA patterns", which led screen readers to report incomplete information. 4.7.1 fixed DataGridViewCell read-only reporting — [dotnet/docs: What's new in accessibility (.NET Framework)](https://github.com/dotnet/docs/blob/main/docs/framework/whats-new/whats-new-in-accessibility.md)
- The dotnet/winforms epic "Implement UIA provider for all controls" (#3421) was opened June 2020, with milestones from .NET 5 through .NET 8. It was closed 6 Jan 2024. Marked **Done**: DataGridView (plus its editing panel and textbox editing control), ToolStrip, ListView (PR #3224), TreeView (PR #6432), PropertyGrid, MonthCalendar (PR #2090), Button, CheckBox, ComboBox (TextPattern PR #4540), Label, ListBox (ScrollItem PR #935), TextBox, MaskedTextBox, TabControl, MenuStrip, DateTimePicker, WebBrowser. Still **in progress**: RichTextBox. **Future/unscheduled**: AxHost (ActiveX hosting), BindingNavigator, MdiClient, the MDI window list/control strips, PrintControllerWithStatusDialog and others — [dotnet/winforms #3421](https://github.com/dotnet/winforms/issues/3421)
- A guide recommends always using DataGridView over the legacy DataGrid control, because DataGrid lacks the accessibility improvements — [LinkedIn: UI Automation, An Incomplete Guide for UI builders (Guy Barker, ex-Microsoft)](https://www.linkedin.com/pulse/ui-automation-incomplete-guide-builders-part-1-guy-barker)
- FlaUI FAQ, WinForms-specific UIA2/UIA3 differences: the WinForms Slider (TrackBar) gives correct values only in UIA2, and UIA3 always reports 0–100. The WinForms Spinner (NumericUpDown) "does not work at all in UIA2", and in UIA3 values can be read and set via the nested edit control. RangeValuePattern is unusable in both. Do not mix UIA2 and UIA3 in one process — [FlaUI Wiki FAQ](https://github.com/FlaUI/FlaUI/wiki/FAQ)
- UiPath's docs on third-party .NET UI suites (DevExpress) say "Inject .NET Code" is for .NET apps that "do not expose traditional automation technologies (Active Accessibility – AA, UI Automation - UIA) or when such technologies are exposed in a limited way". In other words, third-party WinForms grids are a known weak point — [UiPath: Troubleshooting – enable support in DevExpress](https://docs.uipath.com/activities/other/latest/ui-automation/troubleshooting-enable-support-in-devexpress)

**WPF**
- Microsoft: "all WPF control elements that provide information or support for user interaction have full native support for UI Automation" — [Microsoft Learn: UI Automation Support for Standard Controls](https://learn.microsoft.com/en-us/dotnet/framework/ui-automation/ui-automation-support-for-standard-controls)
- .NET 4 added **ItemContainerPattern** and **VirtualizedItemPattern** "to fix inconsistent virtualization behavior". ItemContainerPattern.FindItemByProperty "enables searching the whole tree irrespective of it being virtualized". `IsVirtualizedItemPatternAvailable` tells you whether an element is a virtualized placeholder (2009-era blog, still the mechanism) — [Microsoft archive blog: New WPF features – UIA virtualization](https://learn.microsoft.com/en-us/archive/blogs/llobo/new-wpf-features-uia-virtualization)
- Only realized (de-virtualized) items are fully available as UIA elements. Placeholders may return `UIA_E_ELEMENTNOTAVAILABLE` for property queries. `VirtualizedItem.Realize()` makes full information available. FindItemByProperty "can be slow" when it has to traverse many objects — [Microsoft Learn: ItemContainer control pattern / VirtualizedItem docs](https://learn.microsoft.com/en-us/previous-versions/dd757500(v=vs.85))
- WPF virtualization silently turns off if `ScrollViewer.CanContentScroll="False"` is set up the tree, or if the grid sits inside another ScrollViewer. All rows then exist in the tree, which changes behaviour between apps — [ReoGrid: WPF DataGrid performance 100k rows](https://reogrid.net/articles/wpf-datagrid-large-data/)
- Third-party WPF grids document the same thing: an off-screen item has no row container, so lookups return null — [Xceed DataGrid for WPF: UI Virtualization](https://xceed.com/documentation/xceed-datagrid-for-wpf/UI%20Virtualization.html)
- Microsoft support (2013) documents real UIA-induced **performance degradation** in WPF apps with deep trees (large TreeView/DataGrid), where thousands of elements are exposed to UIA. The workaround is a custom AutomationPeer that returns null children to short-circuit a subtree. That workaround also *hides* the subtree from RPA tools — [MSDN blog: Using a Custom AutomationPeer in Cases of UIA Related Performance Degradation](https://blogs.msdn.microsoft.com/dsui_team/2013/08/28/using-a-custom-automationpeer-in-cases-of-uia-related-performance-degradation/)

**WinUI 3 / Windows App SDK**
- ContentDialog is not a top-level window: "the ContentDialog class is not a top-level window concept, it is a helper for a window", unlike WPF modal windows (design discussion) — [microsoft-ui-xaml #2848](https://github.com/microsoft/microsoft-ui-xaml/issues/2848)
- A Microsoft Q&A thread reports that ContentDialog does not freeze the whole window: users can keep interacting with the window behind it, there is no built-in way to block it, and only one ContentDialog per window is allowed at a time — [Microsoft Q&A: WIN UI 3.0 issues](https://learn.microsoft.com/en-my/answers/questions/5776918/win-ui-3-0-issues)
- The WinUI 3 migration guide says ContentDialog and Popup need their `XamlRoot` set when used in desktop apps — [Microsoft Learn: User interface migration (WinUI 3)](https://learn.microsoft.com/en-ie/windows/apps/windows-app-sdk/migrate-to-windows-app-sdk/guides/winui3)
- Community "WindowedContentDialog" libraries exist to show ContentDialog in a real separate window, so apps vary: some dialogs are in-tree overlays and some are separate windows — [GitHub: SuGar0218/WindowedContentDialog](https://github.com/SuGar0218/WindowedContentDialog)
- WinUI 3 menus, flyouts and combo lists open as a separate window titled "Pop-upHost"/"PopupHost". A flyout that does not fit in its window is hosted in a separate popup window (PopupHost / `Microsoft.UI.Content.PopupWindowSiteBridge`) — [microsoft-ui-xaml #12516](https://github.com/microsoft/microsoft-ui-xaml/issues/12516); [microsoft-ui-xaml #11068](https://github.com/microsoft/microsoft-ui-xaml/issues/11068)
- Bug: minimizing a window with open popups leaves "ghost" PopupHost HWNDs that block pointer input after restore — [microsoft-ui-xaml #11068](https://github.com/microsoft/microsoft-ui-xaml/issues/11068)
- Bug: busy cursor shown over a windowed MenuFlyout/ContextFlyout popup until the mouse moves (open late 2026) — [microsoft-ui-xaml #12516](https://github.com/microsoft/microsoft-ui-xaml/issues/12516)
- pywinauto: "The window becomes invalid after the PopupHost appears when dropping down a menu flyout or picker". PopupHost appeared as a Pane-type child, and a PopupHost was reported still covering the whole window after a menu closed — [pywinauto #1430](https://github.com/pywinauto/pywinauto/issues/1430)
- vercel-labs/agent-desktop PR #517 (Windows 11 Notepad, a WinUI app): the owner window's UIA tree announces each open popup as a `window` child named "Pop-up". A rooted read of that child returns the menu items. Window-scoped automation "lost visibility as soon as a menu opened" until the tool started following these announcements. The menu-bar control carries the `menu` role and was misread as an open menu — [vercel-labs/agent-desktop PR #517](https://github.com/vercel-labs/agent-desktop/pull/517)
- ItemsRepeater has "no default UI or interaction policies" and supports virtualization only when hosted in a virtualizing host. Its UIA exposure is whatever peers the app author supplies — [Microsoft Learn: ItemsRepeater](https://learn.microsoft.com/en-us/windows/apps/develop/ui/controls/items-repeater)

**UWP (legacy)**
- UWP apps run in an AppContainer and are hosted by `ApplicationFrameHost.exe`, so the process in Task Manager is not the app's process. The shell title bar (min/max/close) belongs to ApplicationFrameHost and is not in the app's UIA tree. Apps have no standalone exe and must be launched by AUMID (`PackageFamilyName!AppId`, found via `Get-StartApps`). Controls use the same XAML UIA mappings as WinUI 3. The client needs `uiAccess=true` and must run from a trusted location or "element children may be inaccessible". DirectComposition media surfaces are absent from the UIA tree. Cold start takes several seconds — [Flawright guide: UWP / Store Apps](https://jerrettdavis.github.io/Flawright/guides/uwp-store-apps.html)
- NVDA handled a related isolated-process case by walking up to the element whose class is "ApplicationFrameWindow" and using its HWND. The UIA ProcessId can differ from the real process — [nvaccess/nvda #7600](https://github.com/nvaccess/nvda/issues/7600)

**.NET MAUI on Windows**
- MAUI uses `Element.AutomationId`, which "may only be set once" and is mapped to the platform automation identifier — [Microsoft Learn: Element.AutomationId](https://learn.microsoft.com/dotnet/api/microsoft.maui.controls.element.automationid)
- Microsoft's own MAUI Appium sample uses WinAppDriver on Windows ("make sure to use version 1.2.1. Other versions might not work") — [Microsoft Learn sample: .NET MAUI UI testing with Appium and NUnit](https://learn.microsoft.com/en-us/samples/dotnet/maui-samples/uitest-appium-nunit); [.NET Blog, June 2024](https://devblogs.microsoft.com/dotnet/dotnet-maui-ui-testing-appium)
- Telerik KB: on Windows, **AutomationId does not work for ContentView, Layouts and controls inheriting them** (links a dotnet/maui issue) — [Telerik KB: Automated tapping on dropdown items in Telerik UI for .NET MAUI](https://www.telerik.com/maui-ui/documentation/knowledge-base/automated-tapping-dropdown-items-telerik-maui)

**WebView2 inside WinForms/WPF/Win32**
- Setting `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=9222` before launch makes WebView2 listen for CDP. Playwright then attaches with `connectOverCDP`, and the port must match — [Playwright docs: WebView2](https://playwright.dev/docs/webview2); [Meziantou: Debugging WebView2 using Playwright in .NET](https://www.meziantou.net/debugging-a-webview2-using-playwright-in-dotnet.htm)
- Microsoft also documents a per-app registry policy, `HKCU\Software\Policies\Microsoft\Edge\WebView2\AdditionalBrowserArguments`, as an alternative to the env var — [Microsoft Learn: Debug WebView2 apps with VS Code](https://learn.microsoft.com/en-us/microsoft-edge/webview2/how-to/debug-visual-studio-code)
- Microsoft's WebView2 IDL reference warns that combining the debugging env vars exposes WebView contents to third-party debuggers. This is a governance point for regulated or healthcare sites — [MicrosoftDocs webview2-idl](https://github.com/MicrosoftDocs/webview2-win32-reference/blob/live/0-8-355/webview2-idl.md)
- Field notes from a UIA helper project (anecdotal):
  - The CDP endpoint appeared only after the env var was set (Edg/148).
  - The app must be fully closed first, because single-instance WebView2 apps just re-activate the existing process and ignore the variable.
  - The UIA tree showed wrapper nodes ("WebViewHandler", "BrowserRootView", "... - Web content"), but these "don't guarantee that the inner DOM or accessibility tree is exposed through UIA".
  - Custom HTML elements meant role queries returned nothing.
  — [RCC-Automation/windows-uia-helper WEBVIEW_CHROMIUM_NOTES.md](https://github.com/RCC-Automation/windows-uia-helper/blob/main/WEBVIEW_CHROMIUM_NOTES.md)
- WebView2 content is exposed through UIA "when the browser (Edge/WebView2) has accessibility enabled" (community answer, not official doc) — [Microsoft Q&A](https://learn.microsoft.com/en-us/answers/a/12751458)
- Chromium's own docs say its native UIA *provider* "is currently under development", enabled with `--enable-features=UiaProvider`. Text is exposed via TextPattern — [Chromium docs: UI Automation](https://chromium.googlesource.com/chromium/src/+/HEAD/docs/accessibility/browser/uiautomation.md)
- FlaUI FAQ: Chrome has "no accessibility by default". Enable it with `--force-renderer-accessibility` or chrome://accessibility — [FlaUI Wiki FAQ](https://github.com/FlaUI/FlaUI/wiki/FAQ)

### Inferences
- **WinUI 3 is the highest-value new target for winrpa.** Its quirks (PopupHost windows, overlay ContentDialog, TextPattern-only RichEditBox) differ in kind from the VCL/LCL problems already found. winrpa's window-scoped searches would miss open menus and flyouts unless it also enumerates same-process top-level windows, or follows the "Pop-up" child announcement.
- WinUI 3 ContentDialog is in the main window's tree, not a #32770 dialog. Any "wait for dialog window" logic tuned on Win32/Delphi will not fire. A modality check based on HWND enabled-state will also report the main window as interactive.
- For WPF, winrpa should support ItemContainerPattern.FindItemByProperty + VirtualizedItemPattern.Realize + ScrollItemPattern.ScrollIntoView. Without these, any "read all rows" function silently returns only visible rows.
- For WinForms, results will differ sharply between .NET Framework 4.x apps (MSAA-bridged DataGridView, fewer patterns) and .NET 8+ apps (native UIA providers). Testing both builds of one sample app is worthwhile.
- WebView2 hosts are close to winrpa's existing CDP path. The new work is discovering that the host embeds WebView2 and re-launching with the env var, plus handling single-instance apps and the security warning.
- `--remote-debugging-port` and accessibility flags are injected into a vendor's app. In a healthcare or regulated site this may need change-control approval.

### Gaps
- Window class names were not verified from a primary source in this session, though they are widely reported: WinUI 3 top-level `WinUIDesktopWin32WindowClass` with a `Microsoft.UI.Content.DesktopChildSiteBridge` child, WPF `HwndWrapper[...]`, WinForms `WindowsForms10.*`, UWP `ApplicationFrameWindow`/`Windows.UI.Core.CoreWindow`, WebView2 `Chrome_WidgetWin_0/1` and `Chrome_RenderWidgetHostHWND`. winrpa should confirm them with Inspect/Accessibility Insights on real builds.
- Not confirmed from a source: WinForms AutomationId comes from `Control.Name`, and WPF/WinUI AutomationId falls back to `x:Name` when `AutomationProperties.AutomationId` is unset.
- No source found on WinUI 3 UIA tree depth or slow UIA response times specifically. Only the general guidance that FindItemByProperty can be slow, plus the 2013 WPF deep-tree performance article.
- No primary source found on how Chromium/WebView2 lazily enables its renderer accessibility tree on first UIA client request. Practical behaviour should be tested.
- MFC: no sources gathered. Based on prior knowledge, standard MFC dialogs and controls are Win32 common controls, so they should behave like the already-tested raw Win32 app. Owner-draw/Feature-Pack controls (CMFCRibbonBar, CMFCPropertyGridCtrl, CMFCToolBar) are custom-drawn and rely on MSAA implementations of varying quality. This is unverified.
- No source confirmed whether WinForms/WPF MessageBox and OpenFileDialog/SaveFileDialog use the native common dialogs (Win32 #32770 MessageBox and the IFileDialog shell dialog). Prior knowledge says yes: they wrap the Win32 dialogs, so they should match winrpa's already-working #32770 handling. WinUI 3 has no MessageBox: apps use ContentDialog or Win32 MessageBox. The file pickers (Windows.Storage.Pickers / newer Microsoft.Windows.Storage.Pickers) open the shell file dialog. Unverified here.

---

## Q2. Which frameworks are most common in real enterprise / healthcare LOB apps today?

### Takeaway
No reliable 2025–2026 survey percentages were found for WPF, WinUI or MAUI. The only figure is secondhand: about 28% of .NET developers still work on WinForms (JetBrains 2025, via a blog). Healthcare imaging SDKs (LEADTOOLS) target WinForms and WPF. The evidence supports WinForms and WPF as the dominant Microsoft-stack LOB frameworks. WinUI 3 and MAUI are a small, newer share, and WebView2 hybrids are growing.

### Cited Findings
- A Medium post claims the JetBrains Developer Ecosystem Survey 2025 found "approximately 28% of .NET developers still work with Windows Forms applications". This is secondhand and not verified against the JetBrains report — [Medium: Is WinForms Dead in 2026?](https://medium.com/@artillustration391/is-winforms-dead-in-2026-i-looked-at-the-data-so-you-dont-have-to-a8a6c3960669)
- An older informal claim (Hacker News, 2021) says JetBrains' 2021 survey showed WinForms as the most-used desktop GUI framework. This is unverified — [Hacker News thread](https://news.ycombinator.com/item?id=29425644)
- The LEADTOOLS PACS Workstation Framework (a common commercial medical-imaging SDK) targets .NET Framework/WinForms. Older modules shipped WPF/XAML controls. The vendor markets it for radiology, cardiology, mammography and ophthalmology — [LEADTOOLS PACS Workstation Framework](https://leadtools.com/sdk/medical/pacs-workstation-framework); [LEADTOOLS WinForms Medical Workstation Viewer tutorial](https://www.leadtools.com/help/sdk/tutorials/dotnet-fx-winforms-configure-and-run-the-medical-workstation-viewer-demo.html)
- UiPath's "applications and technologies automated" page lists WinForms, WPF and Win32 (all since UIA v2016.2), Java, Electron, WebView2 (since v22.4.3, requiring "WebView2 Native Automation" = True), VB6, Silverlight and Qt (widgets only, no QML). **It has no WinUI or UWP row**, which suggests those frameworks are not a priority in its customer base — [UiPath docs: Applications and technologies automated with UI Automation](https://docs.uipath.com/activities/other/latest/ui-automation/ui-automation-applications-and-technologies-automated)
- Commentary pieces (2025–2026) describe Windows native app development as fragmented. They say Microsoft won't revive WinForms but WinForms remains widely used. Treat these as opinion — [DEV: Why Microsoft Won't Revive WinForms](https://dev.to/mtmattei/why-microsoft-wont-revive-winforms-and-what-developers-are-using-instead-3bla); [DEV: Windows Native App Development Is a Mess](https://dev.to/onsen/windows-native-app-development-is-a-mess-302d)

### Inferences
- For healthcare (cardiology information systems, PACS viewers, EMR thick clients), the likely mix is:
  - **WinForms + third-party grid suites** (DevExpress/Infragistics/Telerik)
  - **WPF** (newer viewers)
  - **Delphi** (already covered by winrpa)
  - **WebView2/CEF hybrids** in newer products
  - Java/Citrix delivery for some EMRs (out of scope here)

  WinUI 3 and MAUI are unlikely in installed hospital software today, given their newness and the absence of a UiPath support row.
- Prioritizing WinForms (.NET Framework 4.8 *and* .NET 8+) and WPF test apps, ideally with a third-party grid, matches the most likely real targets. WinUI 3 is the forward-looking test.

### Gaps
- Not found: an authoritative JetBrains or Stack Overflow 2024–2026 figure for WPF, WinUI 3 or MAUI desktop share.
- Not found: a published breakdown of UI frameworks in named healthcare products (e.g., Epic Hyperspace, GE MUSE, Philips IntelliSpace, Siemens syngo). Vendor tech stacks are rarely published. Inspecting installed clients (window class names) would be the reliable route.

---

## Q3. WinUI 3 specifics: tree depth, popups in separate HWNDs, ListView/ItemsRepeater virtualization, slow UIA responses?

### Takeaway
Separate popup HWNDs are confirmed and are the main WinUI 3 automation hazard. They come with real bugs: ghost PopupHost windows block input, and a stale PopupHost can cover the window. ContentDialog is an in-window overlay and is not truly modal. Virtualized lists expose only realized items. No hard evidence was found on WinUI-specific UIA slowness or excessive depth.

### Cited Findings
- Menus, flyouts and combo dropdowns open in a separate window titled "Pop-upHost"/"PopupHost". Oversized flyouts are hosted via `Microsoft.UI.Content.PopupWindowSiteBridge` — [microsoft-ui-xaml #12516](https://github.com/microsoft/microsoft-ui-xaml/issues/12516); [microsoft-ui-xaml #11068](https://github.com/microsoft/microsoft-ui-xaml/issues/11068)
- Microsoft's own winapp CLI says WinUI "menus, dropdowns, flyouts and tooltips often have their own native window". Its `--root` queries "do not search unrelated popup windows", so popups must be targeted explicitly — [Microsoft Learn: winapp CLI](https://learn.microsoft.com/en-us/windows/apps/dev-tools/winapp-cli/ui-automation)
- The owner window's UIA tree announces an open popup as a `window` child named "Pop-up". Reading under it yields the items. Tools that scope to the main window lose the menu otherwise — [vercel-labs/agent-desktop PR #517](https://github.com/vercel-labs/agent-desktop/pull/517)
- Ghost PopupHost HWNDs after minimize/restore block pointer events. This matters for SendInput clicks — [microsoft-ui-xaml #11068](https://github.com/microsoft/microsoft-ui-xaml/issues/11068)
- PopupHost made pywinauto's window handle "invalid" and was reported still covering the window after the menu closed — [pywinauto #1430](https://github.com/pywinauto/pywinauto/issues/1430)
- ContentDialog is an in-window helper, not a top-level window. It does not block interaction with the window behind it, and only one is allowed per window — [microsoft-ui-xaml #2848](https://github.com/microsoft/microsoft-ui-xaml/issues/2848); [Microsoft Q&A](https://learn.microsoft.com/en-my/answers/questions/5776918/win-ui-3-0-issues)
- ItemsRepeater: virtualization only with a virtualizing host, and no built-in interaction or automation policies — [Microsoft Learn: ItemsRepeater](https://learn.microsoft.com/en-us/windows/apps/develop/ui/controls/items-repeater)
- Only realized items are full UIA elements. FindItemByProperty can be slow on large collections — [Microsoft Learn: ItemContainer pattern](https://learn.microsoft.com/en-us/previous-versions/dd757500(v=vs.85))
- RichEditBox exposes only the read-only TextPattern, with no ValuePattern, so typing via keyboard is required — [Microsoft Learn: winapp CLI](https://learn.microsoft.com/en-us/windows/apps/dev-tools/winapp-cli/ui-automation)
- MAUI-on-Windows inherits all of this, since it renders through WinUI 3. It adds that AutomationId fails on ContentView/Layout-derived controls — [Telerik KB](https://www.telerik.com/maui-ui/documentation/knowledge-base/automated-tapping-dropdown-items-telerik-maui)

### Inferences
- For winrpa, add a WinUI 3 test that covers:
  - opening a MenuFlyout, ComboBox, CommandBar overflow and DatePicker, then selecting items from the PopupHost window
  - detecting and dismissing a ContentDialog that lives in the main tree
  - typing into RichEditBox
  - scrolling a virtualized ListView/ItemsView of about 10k items
  - minimize/restore with a popup open, to check for ghost windows intercepting SendInput clicks
- The Delphi "invisible grid" finding has a WinUI analogue: an ItemsRepeater with custom item templates and no peers. Test that it is not opaque.

### Gaps
- Not found: measured UIA latency or tree-depth figures for WinUI 3 versus WPF/WinForms. winrpa's own timing harness (like the VCL vs LCL ~5x finding) would produce novel data.
- Not found: authoritative documentation for packaged vs unpackaged WinUI 3 differences in UIA. Plausibly none for UIA, with differences only in launch (AUMID vs exe) and file-picker behaviour. Unverified.
- Not found: XAML Islands (WinUI content hosted in WinForms/WPF via `DesktopWindowXamlSource`) UIA behaviour. Expect a child-HWND boundary with a separate provider root. Unverified.

---

## Q4. WPF specifics: DataGrid virtualization, unrealized off-screen items, AutomationPeer behaviour, custom controls without peers

### Takeaway
WPF has the most complete native UIA of the Microsoft frameworks. The gaps are virtualization (rows and cells exist only when realized, and need ItemContainer/VirtualizedItem patterns) and app-authored custom controls or peers that hide or flatten subtrees, sometimes deliberately for performance.

### Cited Findings
- Full native UIA support for all interactive WPF controls — [Microsoft Learn](https://learn.microsoft.com/en-us/dotnet/framework/ui-automation/ui-automation-support-for-standard-controls)
- ItemContainerPattern/VirtualizedItemPattern were added in .NET 4 for virtualized containers. Search via FindItemByProperty, then realize — [Microsoft archive blog](https://learn.microsoft.com/en-us/archive/blogs/llobo/new-wpf-features-uia-virtualization)
- Placeholders can return `UIA_E_ELEMENTNOTAVAILABLE`. Off-screen non-virtualized items should support ScrollItemPattern.ScrollIntoView — [Microsoft Learn: ItemContainer/VirtualizedItem](https://learn.microsoft.com/en-us/previous-versions/dd757500(v=vs.85))
- Virtualization can be silently disabled by app layout (`CanContentScroll=False`, nested ScrollViewer), so different apps with the same control behave differently — [ReoGrid article](https://reogrid.net/articles/wpf-datagrid-large-data/)
- Apps may install custom AutomationPeers that return no children to avoid UIA performance collapse on large trees. RPA then sees an empty pane — [MSDN blog 2013](https://blogs.msdn.microsoft.com/dsui_team/2013/08/28/using-a-custom-automationpeer-in-cases-of-uia-related-performance-degradation/)
- WPF RichTextBox has no settable ValuePattern, only TextPattern — [Microsoft Learn: winapp CLI](https://learn.microsoft.com/en-us/windows/apps/dev-tools/winapp-cli/ui-automation)
- The DataGrid control type spec (Grid/Table/Selection patterns) is defined in UIA docs — [Microsoft Learn: UIA DataGrid control type](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-supportdatagridcontroltype)

### Inferences
- A WPF test app for winrpa should include a DataGrid with 50k rows (virtualizing on and off), a TreeView, a custom-drawn `FrameworkElement` with no `OnCreateAutomationPeer`, and a templated UserControl. This mirrors the TStringGrid/TSpeedButton findings for Delphi.
- WPF is the framework where winrpa is most likely to "just work" for standard controls. Its value as a test target is the virtualization and custom-peer edge cases.

### Gaps
- No source was gathered on the exact WPF behaviour for custom controls without peers. Prior knowledge: elements without a peer are skipped, and their peer-having descendants are surfaced to the nearest ancestor peer. Pure-drawn content (OnRender) is invisible. Unverified here.
- No 2024–2026 dotnet/wpf GitHub issues were retrieved on DataGrid UIA bugs.

---

## Q5. WinForms specifics: DataGridView exposure (MSAA/legacy?), owner-drawn controls, ToolStrip

### Takeaway
On .NET Framework, DataGridView and several others reach UIA through the MSAA bridge, with Grid/Table added via IAccessibleEx. In .NET 5–8, Microsoft implemented UIA providers for DataGridView, ToolStrip, ListView, TreeView, PropertyGrid and most others (epic closed January 2024). Remaining gaps are RichTextBox, MDI pieces and ActiveX hosts (AxHost), plus anything owner-drawn or from third-party suites.

### Cited Findings
- .NET Framework doc: DataGrid, DataGridView and BindingSource are exposed to UIA only via MSAA — [Microsoft Learn](https://learn.microsoft.com/en-us/dotnet/framework/ui-automation/ui-automation-support-for-standard-controls)
- .NET Framework 4.8.1 added missing UIA patterns to WinForms controls — [dotnet/docs accessibility what's-new](https://github.com/dotnet/docs/blob/main/docs/framework/whats-new/whats-new-in-accessibility.md)
- .NET 5–8 epic: DataGridView, ToolStrip, ListView, TreeView, PropertyGrid and MonthCalendar are Done. RichTextBox is in progress. AxHost, MdiClient, BindingNavigator and others are "Future". The epic was closed January 2024 — [dotnet/winforms #3421](https://github.com/dotnet/winforms/issues/3421)
- FlaUI: WinForms TrackBar and NumericUpDown behave differently under UIA2 and UIA3. winrpa uses the UIA3 COM client, so expect NumericUpDown to work via its inner edit, but TrackBar range to be wrong (0–100) — [FlaUI FAQ](https://github.com/FlaUI/FlaUI/wiki/FAQ)
- Third-party .NET control suites (DevExpress) may expose AA/UIA "in a limited way", and UiPath resorts to code injection for them — [UiPath DevExpress troubleshooting](https://docs.uipath.com/activities/other/latest/ui-automation/troubleshooting-enable-support-in-devexpress)
- A 2026 blog on WinForms automation exists ("WinForms Automation the Right Way in 2026"). It was not fetched, so its content is unverified — [lapu.ai blog](https://lapu.ai/blog/automate-winforms-application)

### Inferences
- Owner-drawn WinForms controls (OwnerDraw ListBox/ListView/TabControl, custom `OnPaint` UserControls) will look like the Delphi TSpeedButton case: a named or unnamed pane with no children. Test one explicitly.
- ToolStrip items are not HWNDs. On .NET Framework they come through the MSAA bridge, and on .NET 8+ through native providers. ToolStrip dropdowns open in separate `ToolStripDropDown` top-level windows, an analogue of the WinUI PopupHost issue (prior knowledge, unverified).
- Two sample builds (net48 and net8.0-windows) of the same WinForms app would show the legacy vs modern provider difference directly.

### Gaps
- No primary source confirmed which DataGridView patterns (Grid/Table/Value/Invoke) are exposed per .NET version, or whether cell editing via ValuePattern works on .NET 8+. Hands-on testing is needed.
- No source on .NET 9/10 WinForms accessibility changes after the epic closed.

---

## Q6. What RPA vendors and test tools say about these frameworks

### Takeaway
UiPath officially lists WinForms, WPF, Win32, WebView2 and Electron, but not WinUI/UWP. Microsoft's WinAppDriver is effectively abandoned. NovaWindows and FlaUI-based drivers are the current open alternatives, and Microsoft's own 2026 `winapp ui` CLI is a new UIA reference implementation.

### Cited Findings
- UiPath: WinForms, WPF and Win32 are supported via Active Accessibility since UIA v2016.2. WebView2 is supported since v22.4.3, and Electron since v22.10, both requiring "WebView2 Native Automation". Qt is widgets-only. No WinUI/UWP row — [UiPath docs](https://docs.uipath.com/activities/other/latest/ui-automation/ui-automation-applications-and-technologies-automated)
- The Appium Windows Driver supports UWP, WinForms, WPF and classic Win32 by proxying WinAppDriver. Its README says WinAppDriver "has not been maintained by Microsoft for years" and recommends NovaWindows Driver as a drop-in replacement. Driver 5.x requires Appium 3 — [appium/appium-windows-driver](https://github.com/appium/appium-windows-driver)
- WebdriverIO docs advise against Appium Windows Driver because Microsoft stopped maintaining WinAppDriver and it has "a lot of known bugs" — [WebdriverIO: Windows desktop testing](https://webdriver.io/docs/desktop-testing/windows)
- FlaUI.WebDriver exists because WinAppDriver "has many open issues, is not actively maintained and is not yet open source". It supports UIA3 only — [FlaUI.WebDriver](https://github.com/FlaUI/FlaUI.WebDriver)
- NovaWindows Driver (Automate The Planet) is built for Appium 2/3 — [appium-novawindows-driver](https://github.com/AutomateThePlanet/appium-novawindows-driver)
- Microsoft's MAUI Appium sample still pins WinAppDriver 1.2.1 for Windows — [Microsoft Learn sample](https://learn.microsoft.com/en-us/samples/dotnet/maui-samples/uitest-appium-nunit)
- Microsoft's `winapp ui` CLI (2026) is a library on `net10.0-windows`. It is UIA-pattern-first with input-injection fallback and explicit popup-window enumeration, a design very close to winrpa's — [Microsoft Learn: winapp CLI](https://learn.microsoft.com/en-us/windows/apps/dev-tools/winapp-cli/ui-automation)
- FlaUI FAQ: mouse-driven tests need an interactive desktop session (no closed RDP; use `tscon`). Pattern-only tests can run without one — [FlaUI FAQ](https://github.com/FlaUI/FlaUI/wiki/FAQ)

### Inferences
- Microsoft's `winapp ui` framework table and caveats (popup windows, RichEditBox/RichTextBox, WebView2 coordinate clicks) are a good external benchmark. winrpa could run the same scenarios and compare.
- The SendInput path in winrpa inherits FlaUI's desktop-session constraint. Unattended healthcare deployments over RDP need the `tscon` approach.

### Gaps
- Not found: Power Automate Desktop, Automation Anywhere or Blue Prism documentation statements on WinUI 3/UWP/MAUI support. Their pages were not retrieved in this session.
- Not found: a primary Microsoft statement formally deprecating WinAppDriver. Only third-party maintainers' statements.
