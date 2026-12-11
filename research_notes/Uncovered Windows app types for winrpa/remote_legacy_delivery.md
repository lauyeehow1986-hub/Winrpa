# Remote, legacy and "hard" Windows app delivery modes: what a local UIA client can see, how others automate it, and how to simulate it on Windows 11 Home

Scope note: research only, nothing installed or downloaded. Searches run 11-12 Dec 2026. Where a fact comes from a search-result summary rather than a fetched primary page this is stated. Simulation recipes are proposed test designs (Inferences), not tested procedures.

## 1. Remote delivery: Citrix Virtual Apps / RemoteApp / RDP / AVD / VMware (Omnissa) Horizon

### Takeaway
To a client-side automation tool, a remoted application is an image: Microsoft's own RPA documentation says that when an app is reachable only through a VDI, Power Automate "can access only the image of the desktop of the remote machine". Both Microsoft and UiPath solve this with an agent installed **inside** the remote session that talks back over a Citrix/RDP virtual channel, and keep image/OCR as the fallback. winrpa has neither today.

### Cited Findings
- Power Automate for desktop reads desktop apps through their accessibility API, "However, when the application is only accessible through a VDI, then Power Automate for desktop can access only the image of the desktop of the remote machine." — [Microsoft Learn: Automate on virtual desktops](https://learn.microsoft.com/en-us/power-automate/desktop-flows/virtual-desktops)
- Microsoft's fix is "Power Automate agent for virtual desktops": PAD is installed on the developer/runner machine, the agent is copied to the Citrix or RDP virtual desktop and installed there with administrator rights. — [Microsoft Learn: virtual desktops](https://learn.microsoft.com/en-us/power-automate/desktop-flows/virtual-desktops)
- The agent shipped in preview July 2022 and reached GA in October 2022 for "UI automation for desktop apps in a Citrix or Microsoft RDP virtual desktop". — [PAD July 2022 update](https://powerautomate.microsoft.com/en-us/blog/power-automate-for-desktop-july-2022-update); [PAD Oct 2022 update](https://microsoft.com/en-us/power-platform/blog/?p=9249)
- The agent can be blocked by Citrix's "Virtual channel allow list" policy (Enabled/Default); the agent must be running and the plugin registered on the remote side. — [Microsoft Learn: error remote desktop not found](https://learn.microsoft.com/en-us/troubleshoot/power-platform/power-automate/desktop-flows/ui-automation/ui-rdp-automation/error-remote-desktop-not-found)
- Microsoft states customers "can use either this lightweight runtime approach or existing image processing" for Citrix. — [Power Platform release plan 2020 wave 1: Automate Citrix remote apps and remote desktops](https://learn.microsoft.com/en-us/power-platform-release-plan/2020wave1/power-automate/run-ui-automation-scripts-virtual-machines)
- UiPath: "Citrix and other remote desktop utilities are usually the target of OCR-based activities, as they only stream an image of the desktop to the user." UiPath offers Click OCR Text / Hover OCR Text, Click Image / Find Image, and anchor-based targeting. — [UiPath OCR activities](https://docs.uipath.com/studio/standalone/latest/user-guide/ocr-activities); [UiPath tutorial: Click relative to scraped text](https://pages.uipath.com/tutorials/citrix-automation-click-scraped-text)
- UiPath also has native Citrix support (selectors generated for Citrix apps after installing its remote runtime/extension), listed with "Remote UI Automation design (Live authoring)". — [UiPath: Citrix configuration steps](https://docs.uipath.com/studio/docs/configuration-steps-citrix); [UiPath Citrix known issues](https://docs.uipath.com/activities/other/latest/ui-automation/known-issues-and-limitations-citrix) (the "about automating Citrix technologies" overview URL returned 404 on fetch, 12 Dec 2026)
- A UiPath community answer: when UiPath runs only on the client machine "you will not be able to acquire the relevant UiElement Selector details and thus, will have to resort to image-based recognition/OCR". — [UiPath forum: Citrix only via OCR](https://forum.uipath.com/t/citrix-only-via-ocr-techniques/164832) (community source)
- Operational hazard for RDP-driven bots: a minimised RDP window stops rendering; Microsoft's fix is the `RemoteDesktop_SuppressWhenMinimized` DWORD = 2 under `HKLM\Software\Wow6432Node\Microsoft\Terminal Server Client`. A locked desktop also breaks UI automation. — [Microsoft Learn: UIPI issues](https://learn.microsoft.com/en-us/troubleshoot/power-platform/power-automate/desktop-flows/ui-automation/uipi-issues)

### Inferences
- What winrpa sees locally (not verified in this research; to confirm with winrpa's own UIA dump): full-desktop RDP/Citrix/Horizon = one top-level client window (mstsc, Citrix Workspace `wfica32`/CDViewer, Horizon client) whose UIA subtree is a single pane with no remote controls. Seamless RemoteApp / Citrix published apps = local-looking top-level windows (title, taskbar entry, moveable) but still no inner control tree. So winrpa's `window_find` by title may succeed while every element query fails — a useful negative test.
- Two strategies for winrpa: (a) "remote agent" — run winrpa (R + package) inside the remote session itself, which is how real hospital Citrix automation is usually done when IT allows it; (b) "pixel mode" — screenshot + OCR/template match + SendInput into the client window. (b) is the only option when IT forbids installing anything on the Citrix server.
- Keyboard input via SendInput into the focused client window is forwarded to the remote session; PostMessage/WM_CHAR to the client window is unlikely to be reliable (the client reads raw input), so winrpa's PostMessage path should be marked unsupported for remoted apps.

### Simulation on Windows 11 Home (proposed)
- Home cannot host RDP, but it can still run the **mstsc client** (built in) and connect to something else on localhost:
  - **xrdp inside WSL2 Ubuntu**: guides move xrdp to port 3390 (sed on `/etc/xrdp/xrdp.ini`) and connect mstsc to `localhost:3390`, with an Xfce session — [Arm learning path: Connect to WSL using RDP and VNC](https://learn.arm.com/learning-paths/laptops-and-desktops/wsl2/rdp/); [Using xrdp with WSL 2](https://dhuyvett.github.io/Using-xrdp-with-WSL-2). Known flakiness: sessions dropping and xrdp stopping after tens of seconds were reported — [pipedot report](https://pipedot.org/6PC0N). Free (Apache-2.0 xrdp; Ubuntu free). Target app: run the Electron or a Linux build of CardioSys, or a Wine-run Win32 build, inside the WSL desktop. This gives a genuine "mstsc shows pixels only" test without any Windows server.
  - **Windows guest in VirtualBox**: Windows 11 Enterprise 25H2 90-day evaluation ISO from the Microsoft Evaluation Center (registration required; older 23H2 ISO was ~5.8 GB) — [Microsoft Evaluation Center](https://www.microsoft.com/en-us/evalcenter/evaluate-windows-11-enterprise); [iTechtics size note](https://www.itechtics.com/windows-11-23h2-enterprise-iso/). Enterprise is an RDP host, so mstsc on the Home host -> guest via NAT port-forward bound to 127.0.0.1 gives real RDP, and RemoteApp-style seamless windows can be approximated. VirtualBox base package is GPLv3 since 7.0; the Extension Pack is PUEL v12 (personal/educational, non-commercial only, no trial use) — [Oracle VirtualBox 7.2 licensing](https://docs.oracle.com/en/virtualization/virtualbox/7.2/licensing/index.html); [The Register on PUEL change](https://www.theregister.com/2025/07/30/licensing_change_oracle_virtualbox/). The Extension Pack is not needed for RDP-into-guest (guest's own RDP server is used), so avoid it to stay licence-clean.
  - The same VM can host the **"remote agent" test**: install R + winrpa inside the guest and drive CardioSys there, mirroring the PAD/UiPath agent model.
- Citrix / Horizon / AVD: no free self-hostable option was found in this research; all need server licences or cloud subscriptions (see Gaps).

### Gaps
- Exact UIA tree exposed by mstsc / Citrix Workspace / Horizon client windows in 2026 builds was not found in documentation; needs an empirical dump.
- Whether Citrix offers a free trial of Virtual Apps or a free developer tier in Dec 2026 — not found. Omnissa Horizon trial terms — not researched.
- Prevalence numbers for Citrix/VDI in hospitals were not refreshed here (earlier winrpa research covers Epic/PowerChart over Citrix).
- RemoteApp publishing requires Windows Server RDS or Windows Enterprise multi-session/AVD; whether a single-session Enterprise eval can publish RemoteApps without RDS was not verified.

## 2. VNC and browser-based remote desktops (Guacamole, noVNC)

### Takeaway
VNC viewers and HTML5 gateways deliver a framebuffer: a native VNC viewer is one opaque window; Guacamole/noVNC render into a single HTML `<canvas>`, so even winrpa's CDP path sees only a canvas element. These are the easiest "pixels-only" targets to stand up locally for free.

### Cited Findings
- Apache Guacamole is a clientless gateway supporting VNC, RDP and SSH. Release 1.6.0 includes a major rewrite of guacd's server-side protocol optimizer, improved rendering performance and improved Docker support. — [Apache Guacamole 1.6.0 release notes](https://guacamole.apache.org/releases/1.6.0/); [Apache announce list](https://go.mail-archive.com/announce@apache.org/msg10152.html)
- Official Docker images exist for both `guacamole/guacamole` and `guacamole/guacd` (tag 1.6.0); guacd listens on port 4822 and the web app finds it via `GUACD_HOSTNAME`/`GUACD_PORT`. — [Installing Guacamole with Docker](https://guacamole.apache.org/doc/gug/guacamole-docker.html); [Docker Hub guacd tags](https://hub.docker.com/r/guacamole/guacd/tags)
- TigerVNC in WSL: install a desktop metapackage plus `tigervnc-standalone-server`, then point any VNC viewer at `localhost:5901`. — [Arm learning path: Connect to WSL using RDP and VNC](https://learn.arm.com/learning-paths/laptops-and-desktops/wsl2/rdp/)

### Inferences
- Simulation (proposed): (1) TigerVNC server in WSL2 bound to localhost + a Windows VNC viewer (TigerVNC viewer, free GPL) = native opaque-window case; (2) noVNC/websockify in WSL in front of the same server, opened in Chrome/Edge = browser-canvas case that defeats CDP DOM selectors; (3) Guacamole via Docker in WSL (no Docker Desktop licence needed if Docker Engine is installed inside the WSL distro) for an RDP-over-HTML5 case, pointing guacd at the xrdp server from section 1. All servers should bind to 127.0.0.1 and use passwords; VNC without TLS sends weakly protected auth, so never expose 5900-5901 or 8080 beyond loopback.
- Keyboard caveat: browser gateways capture keys in JS; winrpa's SendInput should work, CDP `Input.dispatchKeyEvent` also should, but neither gives readback — verification must be OCR.

### Gaps
- No source fetched for current noVNC / websockify versions or setup (search returned nothing); check noVNC GitHub releases.
- TigerVNC / UltraVNC / TightVNC current Windows versions and licences not verified in this pass.

## 3. Legacy IE / MSHTML: WebBrowser control apps, HTA (mshta.exe), Edge IE mode

### Takeaway
IE mode in Edge is supported "through at least 2029" with a promised one-year retirement notice, so MSHTML-rendered line-of-business apps (common in hospital back-office and older clinical modules) will persist. MSHTML content is exposed through MSAA/UIA (it was the screen-reader path for IE), but not through CDP, so winrpa's browser path does not apply.

### Cited Findings
- IE11 desktop application went out of support for certain OSes on 15 June 2022 and has been permanently disabled on certain Windows 10 versions; "IE mode enables backward compatibility and will be supported through at least 2029. Additionally, Microsoft will provide notice one year prior to retiring IE mode." — [Microsoft Lifecycle FAQ: IE and Edge](https://learn.microsoft.com/en-us/lifecycle/faq/internet-explorer-microsoft-edge) (page updated 2024-02-08)
- VBScript (the language of many HTAs) is deprecated: announced Oct 2023; became a Feature on Demand enabled by default in Windows 11 24H2; phase 2 (around 2027) makes it disabled by default; final removal date undisclosed. — [Microsoft Windows IT Pro blog: VBScript deprecation timelines](https://techcommunity.microsoft.com/blog/Windows-ITPro-blog/vbscript-deprecation-timelines-and-next-steps/4148301). A Neowin report says later Microsoft guidance suggests the FoD might be removed earlier (24H2/25H2) — [Neowin](https://www.neowin.net/news/microsoft-may-disable-vbscript-early-in-windows-11-24h2-25h2-shares-detailed-official-guide/) (secondary; conflicts with the blog's 2027 phase).

### Inferences
- Simulation (proposed, all free and already on the machine): (a) a WinForms app on .NET Framework 4.8 hosting `System.Windows.Forms.WebBrowser` (MSHTML) loading a local CardioSys HTML page — buildable with the VS 18 Community install (the .NET 10 SDK WinForms WebBrowser control is also MSHTML-based on Windows, to verify); (b) an `.hta` file launched with `mshta.exe` if still present (check `C:\Windows\System32\mshta.exe` — not verified); (c) Edge IE mode via Edge's "Allow sites to be reloaded in Internet Explorer mode" setting plus adding `file:///` or `http://localhost` page — note this is a user setting change, so ask before toggling. Use JScript rather than VBScript in the HTA so the test survives the VBScript FoD removal.
- Expected visibility: UIA via the MSAA-to-UIA proxy should expose links, edits and buttons inside MSHTML, but with weaker names/automation IDs than Chromium; CDP will not attach to an IE-mode tab (different engine). winrpa probably needs no new engine here, only tests and maybe an `IAccessible`/`IHTMLDocument2` fallback.

### Gaps
- No primary source found on whether `mshta.exe` remains shipped in Windows 11 25H2 / Dec 2026 or has its own deprecation schedule (the search returned only VBScript material).
- Exact UIA exposure of IE-mode tabs in Edge (whether content appears under the Edge window's UIA tree) not verified.

## 4. Terminal / green-screen (TN3270/5250) and modern TUIs

### Takeaway
3270/5250 emulators are automated in industry through the emulator's own API (HLLAPI/EHLLAPI) or a scriptable headless emulator, not through UI Automation. The x3270 suite includes headless scripting front-ends (s3270, ws3270 on Windows) and a free MVS 3.8j "TK4-" system gives a real 3270 target on localhost. Windows Terminal and conhost expose a UIA TextPattern, so console/TUI text is readable via UIA but without per-widget structure.

### Cited Findings
- x3270 family: c3270 (curses), s3270 "displayless version for writing screen-scraping scripts", ws3270 = native Windows s3270, wc3270 = Windows console client; s3270 opens a telnet session and lets a script control the host login. — [x3270 on SourceForge](https://sourceforge.net/projects/x3270/); [s3270 man page (Debian)](https://dyn.manpages.debian.org/bullseye/s3270/s3270.1.en.html). Latest version not confirmed; the project activity page mentions 4.5 pre-releases/ga5 — [x3270 activity](https://sourceforge.net/p/x3270/activity); a 2025 open ticket reports TLS 1.3 connect issues in wx3270/s3270 — [x3270 support requests](https://sourceforge.net/p/x3270/support-requests).
- MVS 3.8j Tur(n)key 4- (TK4-) v1.00 is a ready-to-run MVS system on Hercules; on Windows it unzips to roughly 500 MB, starts with `MVS.BAT`, and a TN3270 client connects to `localhost:3270` (some guides say use 127.0.0.1). ISPF/SDSF are not included (not public domain). — [Los Rios quick-start guide](https://power.arc.losrios.edu/~auyeunt/teaches/modules/0331/module.html); [Jay Moseley MVS FAQ](https://www.jaymoseley.com/hercules/faq/mvsfaq00.htm); Jay Moseley's from-scratch MVS 3.8j build was updated March 2025 — [jaymoseley.com change history](https://jaymoseley.com/hercules/changes.htm)
- Conhost and Windows Terminal share terminal-area code and a shared UIA provider (added 2019); Windows Terminal raises UIA events for cursor, text and selection changes (2020); both implement `ITextRangeProvider` but not all text units; Narrator relies heavily on TextPattern. Conhost can dispatch UIA notifications but lacks Terminal's `UiaRenderer`. — [Windows Terminal a11y 2023 doc (mirror)](https://cdn05042023.gitlink.org.cn/folkslinux/windows-terminal/src/branch/main/doc/terminal-a11y-2023.md); [microsoft/terminal spec #13666](https://github.com/microsoft/terminal/issues/13666) (proposal; status may have changed)
- UI Automation TextPattern overview (concepts: document range, text units, attributes) — [Microsoft Learn: UI Automation TextPattern overview](https://learn.microsoft.com/en-gb/dotnet/framework/ui-automation/ui-automation-textpattern-overview)

### Inferences
- winrpa path for green-screen: the most robust option is **not** UIA but wrapping ws3270/s3270 (stdin/stdout or its HTTP/socket script port) from R — screen = 24x80 text buffer with field attributes, deterministic, no OCR. wc3270's console window would still be readable via conhost TextPattern as a second route. HLLAPI requires a commercial emulator DLL (IBM PCOMM, Rocket/Micro Focus Reflection, etc. — paid, not verified here).
- 5250 (IBM i): tn5250j is a free Java emulator; a free public IBM i target (PUB400.com) exists but is a remote internet host, so it violates "localhost only" — prefer TK4- 3270 for offline tests.
- Modern TUIs (Python Textual, Rust Ratatui) in Windows Terminal: UIA sees one text area; widgets, focus and buttons are only character cells, so winrpa needs `rpa_text_read()` over TextPattern plus "find text then click cell" (coordinate maths from character grid) — essentially terminal OCR without OCR. Python 3.14 + `pip install textual` would build a TUI CardioSys clone quickly (a download, so ask first).

### Gaps
- Current wc3270/ws3270 version, licence (believed BSD-style) and download size not confirmed.
- TK4- official download location/licence status in 2026 not confirmed (results noted none); MVS/CE successor not researched.
- tn5250j current status and Java 25 compatibility not researched.

## 5. Pixel-only canvases: DirectX/OpenGL viewports, DICOM viewers, Dear ImGui

### Takeaway
No dedicated sources were fetched in this pass. Immediate-mode and GPU-rendered UIs draw everything into one surface and publish no accessibility tree, so they need the same pixel stack (screenshot + OCR + template matching) as Citrix.

### Cited Findings
- (Shared) UiPath positions image and OCR activities as the fallback whenever a target exposes no selectors — [UiPath OCR activities](https://docs.uipath.com/studio/standalone/latest/user-guide/ocr-activities)

### Inferences
- Simulation (proposed, free, local, no server): build a small Dear ImGui (MIT licence) demo with VS 18 C++ (DX11 backend) or a Python `pygame`/HTML `<canvas>` CardioSys clone that draws login, search box and buttons as pixels. A canvas page in Chrome is especially useful because it isolates "CDP sees `<canvas>` only" from the remote-desktop variables. For DICOM, a free viewer (e.g. Weasis, Java-based) shows an image viewport plus Swing chrome — covers both JAB and pixel cases.
- Test cases worth adding: DPI scaling 100/125/150%, dark vs light theme, anti-aliased fonts, window partially off-screen — all break naive template matching.

### Gaps
- No sourced data on Dear ImGui accessibility work in 2026, or DICOM viewer accessibility; needs a follow-up search.

## 6. Elevated apps (UIPI), UAC secure desktop, lock screen / session 0, tray, toasts, shell dialogs

### Takeaway
A non-elevated winrpa cannot send input or messages to an elevated window (UIPI). The two sanctioned bypasses are running winrpa's R process elevated, or a signed `uiAccess="true"` helper installed in a secure location (Program Files/System32). Nothing reaches the UAC secure desktop or a locked screen; Power Automate's own guidance is "unlock the desktop" and "don't let UAC dialogs appear".

### Cited Findings
- UIPI "prevent[s] lower-privilege applications from sending messages or installing hooks in higher-privilege processes"; same-level messaging is unaffected. — [Microsoft archive blog: What is UIPI](https://learn.microsoft.com/en-us/archive/blogs/vishalsi/what-is-user-interface-privilege-isolation-uipi-on-vista)
- An app requesting UIAccess that meets requirements bypasses most UIPI restrictions and can drive any window via SendInput and set the foreground window; the policy "Only elevate UIAccess applications that are installed in secure locations" is enabled by default. — [Microsoft Learn: UAC - Only elevate UIAccess apps installed in secure locations](https://learn.microsoft.com/pt-br/windows/security/threat-protection/security-policy-settings/user-account-control-only-elevate-uiaccess-applications-that-are-installed-in-secure-locations); [TechNet copy](https://technet.microsoft.com/en-us/library/jj852244.aspx)
- Raymond Chen: UIAccess cannot simply be requested in a manifest; the program must be digitally signed and installed in a protected directory. — [The Old New Thing, 13 Dec 2012](https://devblogs.microsoft.com/oldnewthing/?p=5843)
- Google Project Zero (Feb 2026) on Windows Administrator Protection notes enabling UIAccess is gated by an SE_TCB_NAME privilege check, so a limited user cannot do it. — [Project Zero: Windows Administrator Protection](https://projectzero.google/2026/02/windows-administrator-protection.html)
- Power Automate's error text: "Your application can only send commands to applications of the same or lower elevation. Similarly certain commands are restricted to Accessibility/UIAutomation applications." Listed causes: locked desktop, open UAC dialog, minimised RDP window, elevated target, screen saver, Server Manager auto-start, Windows updates. Fix for elevated target = un-tick "Run this program as an administrator". — [Microsoft Learn: UIPI issues (updated 2026-04-08)](https://learn.microsoft.com/en-us/troubleshoot/power-platform/power-automate/desktop-flows/ui-automation/uipi-issues)

### Inferences
- Simulation (proposed, free, local): build a CardioSys variant with `requestedExecutionLevel level="requireAdministrator"` in its manifest (or launch any build via "Run as administrator"); run the winrpa stress suite from a non-elevated R. Expected: UIA reads may partly work (UIA reads across integrity levels are often allowed while input is not — to verify) but SendInput/PostMessage silently fail. Then rerun from elevated R to show the fix. winrpa should detect target integrity level (`OpenProcessToken` + `TokenIntegrityLevel`) and raise a clear "UIPI: target is elevated" error rather than a timeout.
- UAC secure desktop, lock screen (Winlogon desktop) and session 0 services are out of reach by design; winrpa should detect `OpenInputDesktop` != "Default" and stop. Note that testing the secure desktop requires toggling UAC settings — a security setting change, so ask the user.
- Tray/toasts/shell: notification-area icons and toast notifications live in explorer.exe / ShellExperienceHost and are generally reachable via UIA (Explorer and Settings are UIA-native); these are "awkward" rather than "invisible" and can be simulated with `New-BurntToastNotification`-style PowerShell or a .NET `NotifyIcon` test app. Not sourced in this pass.

### Gaps
- No primary Microsoft page fetched that lists which UIA calls (reads vs pattern invokes) are blocked by UIPI.
- Toast/tray UIA exposure in Windows 11 25H2 not verified.

## 7. Java apps without Access Bridge; Adobe/PDF reader forms

### Takeaway
Java Swing/AWT apps are opaque to UIA unless Java Access Bridge (JAB) is enabled, and JAB is off by default. RPA vendors use JAB for AWT/Swing (and Oracle Forms) and MSAA for SWT. JDK 25 on this machine includes `jabswitch`, so both "JAB off" and "JAB on" are trivially simulated.

### Cited Findings
- "By default, Java Access Bridge is not enabled"; enable with `jabswitch -enable` (from the JDK bin folder) or the Ease of Access Center; disable only via `jabswitch -disable`; restart Java apps after enabling. — [Oracle JDK 26 docs: Enabling and Testing Java Access Bridge](https://docs.oracle.com/en/java/javase/26/access/enabling-testing-java-access-bridge.html); [jabswitch man page (JDK 24)](https://docs.oracle.com/en/java/javase/24/docs/specs/man/jabswitch.html)
- UiPath's Java extension supports AWT-based apps (Swing, Oracle Forms, Fujitsu JBK); SWT apps are automated via Active Accessibility. — [UiPath Java extension](https://docs.uipath.com/studio/docs/java-extension)
- Hyland RPA's Java sensor supports only AWT and Swing. — [Hyland RPA: Enabling the Java Access Bridge](https://support.hyland.com/r/Hyland-RPA/Installation-and-Update/Foundation-23.2/Hyland-RPA-Installation/Hyland-RPA-Designer-and-Activities-Installation/Enabling-the-Java-Access-Bridge)
- Robocorp/Sema4.ai `RPA.JavaAccessBridge` wraps `WindowsAccessBridge-64.dll` (64-bit Windows only; set `RC_JAVA_ACCESS_BRIDGE_DLL`) and recommends UIA-based `RPA.Windows` when an app supports UIA. — [Sema4.ai RPA.JavaAccessBridge](https://sema4.ai/docs/automation/python/rpa-framework/rpa-javaaccessbridge); [java-access-bridge-wrapper on PyPI](https://pypi.org/project/java-access-bridge-wrapper/1.0.0/)

### Inferences
- Simulation (proposed, free): write a Swing CardioSys (JDK 25 already installed), run the winrpa suite with JAB disabled (expect one opaque `SunAwtFrame` window), then `jabswitch -enable` (changes a per-user accessibility setting — confirm with user) and rerun. winrpa would need a JAB backend (call `WindowsAccessBridge-64.dll` via a small C shim or .NET) to read Swing controls; UIA alone sees JAB content only partially through the MSAA bridge (to verify).
- PDF forms: Adobe Acrobat Reader exposes tagged-PDF/form content via MSAA/UIA only when its accessibility options are on, and its doc pane is otherwise a canvas — not sourced in this pass. A free local test is any AcroForm PDF opened in Edge's built-in PDF viewer (Chromium, CDP-reachable for the shell but PDF content in a plugin frame) vs Acrobat Reader (free, proprietary licence, large download — ask first).

### Gaps
- No sourced statement on Acrobat Reader's UIA/MSAA exposure of form fields in 2026.
- JAB + UIA interplay (whether Windows UIA proxies JAB) not sourced.

## 8. What winrpa would need to add (OCR / template matching) — cross-cutting

### Takeaway
An offline pixel engine for winrpa has two realistic OCR choices on Windows: the built-in `Windows.Media.Ocr` WinRT engine (zero install, returns words with bounding boxes, languages = whatever OCR language packs are installed) and Tesseract 5.5.x (Apache-2.0, bundled binary + traineddata). Template matching can be done with OpenCV or plain normalised cross-correlation in C/R.

### Cited Findings
- `Windows.Media.Ocr.OcrEngine`: available since Windows 10 10240 (UniversalApiContract v1); `RecognizeAsync(SoftwareBitmap)` returns `OcrResult` -> `OcrLine` -> `OcrWord` with text and bounding position; properties `AvailableRecognizerLanguages`, `MaxImageDimension`; creation via `TryCreateFromLanguage` / `TryCreateFromUserProfileLanguages`. — [Microsoft Learn: OcrEngine class](https://learn.microsoft.com/uwp/api/windows.media.ocr.ocrengine) (updated 2025-11-21)
- Available languages depend on installed OCR language packs on the device (query `AvailableRecognizerLanguages`); a 2016 blog put the count at 25 languages. — [Microsoft Learn: AvailableRecognizerLanguages](https://learn.microsoft.com/en-us/uwp/api/windows.media.ocr.ocrengine.availablerecognizerlanguages?view=winrt-22621); [Windows Developer blog 2016](https://blogs.windows.com/buildingapps/2016/02/08/optical-character-recognition-ocr-for-windows-10/)
- A search-result summary claimed Microsoft says Windows.Media.Ocr is "only supported for desktop apps with package identity"; the fetched OcrEngine page did not contain that statement. — unverified; see Gaps.
- Tesseract 5.5.0 release notes include a GitHub Action to build the Windows installer and an installer fix; 5.5.3 adds installer improvements. UB Mannheim provides prebuilt Windows installers (its releases page showed v5.4.0.20240606 as newest in the cached snippet). A third-party Windows build packages Tesseract 5.5.2 (March 2026). — [Tesseract 5.5.0 notes](https://newreleases.io/project/github/tesseract-ocr/tesseract/release/5.5.0); [Tesseract 5.5.3 notes](https://newreleases.io/project/github/tesseract-ocr/tesseract/release/5.5.3); [UB Mannheim releases](https://github.com/UB-Mannheim/tesseract/releases); [tesserocr Windows build 5.5.2](https://newreleases.io/project/github/simonflueckiger/tesserocr-windows_build/release/tesserocr-v2.10.0-tesseract-5.5.2)
- UiPath recommends text (OCR) anchors over image anchors for Citrix because image capture is unreliable. — [UiPath tutorial](https://pages.uipath.com/tutorials/citrix-automation-click-scraped-text)

### Inferences
- Suggested winrpa design: `rpa_screenshot(window)` (PrintWindow / BitBlt / Windows.Graphics.Capture) -> `rpa_ocr(img, engine = c("windows","tesseract"))` returning a data frame of words + boxes -> `rpa_click_text("Search")` and `rpa_find_image(template, threshold)`. Windows.Media.Ocr is the best default for an air-gapped, no-install box (the CLAUDE.md constraint of the sibling de-id project); Tesseract (R package `tesseract` from rOpenSci already bundles libtesseract on Windows CRAN binaries — to verify version) as fallback with known language data. Template matching: OpenCV is heavy; a small C NCC routine over grayscale buffers is enough for buttons.
- Verification loop for pixel targets: after each action, OCR the region and assert expected text — the pixel equivalent of winrpa's current UIA readback.
- Prototype test matrix on this Windows 11 Home box, all localhost/free: (1) Chrome `<canvas>` CardioSys; (2) Dear ImGui CardioSys; (3) TigerVNC-in-WSL + viewer; (4) noVNC in browser; (5) mstsc -> xrdp-in-WSL; (6) TK4- + wc3270/ws3270; (7) Swing CardioSys JAB off/on; (8) elevated CardioSys; (9) WebBrowser/HTA CardioSys; optional (10) VirtualBox + Windows 11 Enterprise eval for real RDP and in-session agent.

### Gaps
- Package-identity requirement for Windows.Media.Ocr from an unpackaged process (R / Rscript.exe) is unresolved: sources conflict (search summary vs fetched page). Needs a direct test or a Microsoft Learn "desktop apps / package identity" page.
- `MaxImageDimension` value not retrieved.
- R `tesseract` package bundled engine version not checked.
