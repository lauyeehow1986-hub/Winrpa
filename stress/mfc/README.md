# CardioSys MFC Feature Pack

CardioSys built with Visual C++ and **MFC in a DLL** (`/MD /D_AFXDLL`), using the Feature Pack
controls an MFC line-of-business app of the 2010s is made of. Synthetic data only. The
workflow, message boxes, Save As and the PDF are the same as the Win32 build: they come from
[../win32/core.h](../win32/core.h).

| Part | MFC class | What UIA sees |
|---|---|---|
| Home, Export PDF, Print | `CMFCRibbonBar` buttons (no window handles) | Buttons with names, through the ribbon's MSAA; enabled state follows `ON_UPDATE_COMMAND_UI` |
| Status text | `CMFCRibbonStatusBar` pane | Nothing: the bar is an empty Pane |
| Log in, Search, Open | `CMFCButton` (owner-draw) | Buttons with names |
| Results, documents | `CMFCListCtrl` | List with ListItems and their cell text |
| Tab fields | `CMFCPropertyGridCtrl` | One List named "PropertyList", no children, no Value/Text/Grid pattern |
| Record tabs | `CTabCtrl` | TabItems |

The app is a `CWinApp`, not a `CWinAppEx`: `CWinAppEx` saves the frame layout under HKCU on
exit, and a test target should leave nothing behind.

## Build

Needs the Visual Studio component `Microsoft.VisualStudio.Component.VC.ATLMFC` (VS 2026
Community here, at `C:\Program Files\Microsoft Visual Studio\18\Community`).

```
stress\mfc\build.cmd
```

This writes `build\cardiosys-mfc.exe` (64-bit). It needs the MFC runtime DLLs (`mfc140u.dll`),
which the Visual C++ redistributable installs.

## Run

```
Rscript stress/run_stress.R mfc 9 --direct --fast --chaos 0.2 --seed 11
```

The adapter is [../R/mfc.R](../R/mfc.R). It acts through UIA alone, ribbon included, and reads
the property grid by OCR to check each tab: the tab's field names and the patient's own values
must read (F-pass read-back).
