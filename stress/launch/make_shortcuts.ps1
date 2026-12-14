# Writes desktop-style shortcuts for the CardioSys test apps into this folder, so the stress
# runner can start each app the way a user does: double-click its icon in Explorer.
#   powershell -ExecutionPolicy Bypass -File stress\launch\make_shortcuts.ps1 -Chaos 0.4 -Seed 7 -Fast
param(
  [double]$Chaos = 0.2,
  [int]$Seed = 0,
  [switch]$Fast,
  [int]$Port = 9233,
  # Python with dearpygui installed (a venv's pythonw.exe); the Dear PyGui shortcut is skipped without it.
  [string]$PythonW = $(if ($env:CIS_PYTHONW) { $env:CIS_PYTHONW } else { "$env:USERPROFILE\winrpa-tools\pygui\Scripts\pythonw.exe" })
)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $here

$common = @('--chaos', $Chaos.ToString([Globalization.CultureInfo]::InvariantCulture))
if ($Seed -ne 0) { $common += @('--seed', "$Seed") }
if ($Fast) { $common += '--fast' }

# Delphi output folder depends on the platform/config chosen in the IDE.
$delphi = @('Win32\Release', 'Win32\Debug', 'Win64\Release', 'Win64\Debug', '.') |
  ForEach-Object { Join-Path "$root\pascal" "$_\CardioSysDelphi.exe" } |
  Where-Object { Test-Path $_ } | Select-Object -First 1

$apps = @(
  @{ Name = 'CardioSys Electron'; Exe = "$root\electron\node_modules\electron\dist\electron.exe"
     Args = @("`"$root\electron`"", "--remote-debugging-port=$Port") + $common; Dir = "$root\electron" },
  @{ Name = 'CardioSys Canvas'; Exe = "$root\electron\node_modules\electron\dist\electron.exe"
     Args = @("`"$root\electron`"", '--canvas', '--remote-debugging-port=9236') + $common; Dir = "$root\electron" },
  @{ Name = 'CardioSys Win32'; Exe = "$root\win32\cardiosys-win32.exe"; Args = $common; Dir = "$root\win32" },
  @{ Name = 'CardioSys Win32 50k'; Exe = "$root\win32\build\cardiosys-win32-x64.exe"; Args = @('--rows', '50000') + $common; Dir = "$root\win32" },
  @{ Name = 'CardioSys Win32 50k x86'; Exe = "$root\win32\build\cardiosys-win32-x86.exe"; Args = @('--rows', '50000') + $common; Dir = "$root\win32" },
  @{ Name = 'CardioSys Win32 50k drawn'; Exe = "$root\win32\build\cardiosys-win32-x64.exe"; Args = @('--rows', '50000', '--drawn') + $common; Dir = "$root\win32" },
  @{ Name = 'CardioSys Pascal'; Exe = "$root\pascal\cardiosys-pascal.exe"; Args = $common; Dir = "$root\pascal" },
  @{ Name = 'CardioSys Delphi'; Exe = $delphi; Args = $common; Dir = "$root\pascal" },
  @{ Name = 'CardioSys WPF'; Exe = "$root\wpf\bin\Release\net10.0-windows\CardioSysWpf.exe"; Args = $common; Dir = "$root\wpf" },
  @{ Name = 'CardioSys WebView2'; Exe = "$root\webview2\bin\Release\net10.0-windows\CardioSysWebView2.exe"
     Args = @('--cdp-port', "$($Port + 1)") + $common; Dir = "$root\webview2" },
  @{ Name = 'CardioSys WebView2 no CDP'; Exe = "$root\webview2\bin\Release\net10.0-windows\CardioSysWebView2.exe"
     Args = $common; Dir = "$root\webview2" },
  @{ Name = 'CardioSys Qt'; Exe = "$root\qt\build\CardioSysQt.exe"; Args = $common; Dir = "$root\qt" },
  @{ Name = 'CardioSys WinForms'; Exe = "$root\winforms\build\net48\CardioSysWinForms.exe"; Args = $common; Dir = "$root\winforms" },
  @{ Name = 'CardioSys WinForms legacy'; Exe = "$root\winforms\build\net48-legacy\CardioSysWinForms.exe"; Args = $common; Dir = "$root\winforms" },
  @{ Name = 'CardioSys WinForms net10'; Exe = "$root\winforms\build\net10\CardioSysWinForms.exe"; Args = $common; Dir = "$root\winforms" },
  @{ Name = 'CardioSys WinForms no scroll'; Exe = "$root\winforms\build\net10\CardioSysWinForms.exe"; Args = @('--no-scroll') + $common; Dir = "$root\winforms" },
  @{ Name = 'CardioSys Dear PyGui'; Exe = $PythonW; Args = @("`"$root\dearpygui\cardiosys_dpg.py`"") + $common; Dir = "$root\dearpygui" },
  @{ Name = 'CardioSys Swing'; Exe = "$root\swing\build\CardioSysSwing\CardioSysSwing.exe"; Args = $common; Dir = "$root\swing" },
  @{ Name = 'CardioSys Swing no JAB'; Exe = "$root\swing\build\CardioSysSwing\CardioSysSwing.exe"; Args = @('--no-jab') + $common; Dir = "$root\swing" },
  @{ Name = 'CardioSys WPF 20k'; Exe = "$root\wpf\bin\Release\net10.0-windows\CardioSysWpf.exe"; Args = @('--rows', '20000', '--row-names') + $common; Dir = "$root\wpf" },
  @{ Name = 'CardioSys WPF 20k grouped'; Exe = "$root\wpf\bin\Release\net10.0-windows\CardioSysWpf.exe"; Args = @('--rows', '20000', '--row-names', '--group') + $common; Dir = "$root\wpf" },
  @{ Name = 'CardioSys WPF 20k type names'; Exe = "$root\wpf\bin\Release\net10.0-windows\CardioSysWpf.exe"; Args = @('--rows', '20000') + $common; Dir = "$root\wpf" },
  @{ Name = 'CardioSys WPF 20k no virtualization'; Exe = "$root\wpf\bin\Release\net10.0-windows\CardioSysWpf.exe"; Args = @('--rows', '20000', '--row-names', '--no-virtualize') + $common; Dir = "$root\wpf" },
  @{ Name = 'CardioSys Qt dialog'; Exe = "$root\qt\build\CardioSysQt.exe"; Args = @('--qt-dialog') + $common; Dir = "$root\qt" },
  @{ Name = 'CardioSys MSHTML'; Exe = "$root\mshtml\winforms\bin\Release\net48\CardioSysMshtml.exe"; Args = $common; Dir = "$root\mshtml\winforms" },
  @{ Name = 'CardioSys ATL'; Exe = "$root\atl\build\cardiosys-atl.exe"; Args = $common; Dir = "$root\atl" },
  @{ Name = 'CardioSys AxHost'; Exe = "$root\axhost\build\CardioSysAxHost.exe"; Args = $common; Dir = "$root\axhost" },
  @{ Name = 'CardioSys WPF host'; Exe = "$root\mixed\wpfhost\bin\Release\net10.0-windows\CardioSysWpfHost.exe"; Args = $common; Dir = "$root\mixed\wpfhost" },
  @{ Name = 'CardioSys WPF host net48'; Exe = "$root\mixed\wpfhost\bin\Release\net48\CardioSysWpfHost.exe"; Args = $common; Dir = "$root\mixed\wpfhost" },
  @{ Name = 'CardioSys WinForms host'; Exe = "$root\mixed\formshost\bin\Release\net10.0-windows\CardioSysFormsHost.exe"; Args = $common; Dir = "$root\mixed\formshost" },
  @{ Name = 'CardioSys WinForms host net48'; Exe = "$root\mixed\formshost\bin\Release\net48\CardioSysFormsHost.exe"; Args = $common; Dir = "$root\mixed\formshost" },
  @{ Name = 'CardioSys Flutter'; Exe = "$root\flutter\build\windows\x64\runner\Release\cardiosys_flutter.exe"; Args = $common; Dir = "$root\flutter" },
  @{ Name = 'CardioSys wxPython'; Exe = $PythonW; Args = @("`"$root\wx\cardiosys_wx.py`"") + $common; Dir = "$root\wx" },
  @{ Name = 'CardioSys wxPython grid'; Exe = $PythonW; Args = @("`"$root\wx\cardiosys_wx.py`"", '--grid') + $common; Dir = "$root\wx" },
  @{ Name = 'CardioSys Tkinter 8.6'; Exe = "$env:LOCALAPPDATA\Programs\Python\Python312\pythonw.exe"; Args = @("`"$root\tk\cardiosys_tk.py`"") + $common; Dir = "$root\tk" },
  @{ Name = 'CardioSys Tkinter 9.0'; Exe = 'C:\Python314\pythonw.exe'; Args = @("`"$root\tk\cardiosys_tk.py`"") + $common; Dir = "$root\tk" },
  @{ Name = 'CardioSys CustomTkinter'; Exe = $PythonW; Args = @("`"$root\tk\cardiosys_ctk.py`"") + $common; Dir = "$root\tk" },
  @{ Name = 'CardioSys Flutter no ids'; Exe = "$root\flutter\build\windows\x64\runner\Release\cardiosys_flutter.exe"; Args = @('--no-ids') + $common; Dir = "$root\flutter" },
  @{ Name = 'CardioSys PySide'; Exe = $PythonW; Args = @("`"$root\pyside\cardiosys_qtwidgets.py`"") + $common; Dir = "$root\pyside" },
  @{ Name = 'CardioSys PySide no names'; Exe = $PythonW; Args = @("`"$root\pyside\cardiosys_qtwidgets.py`"", '--no-names') + $common; Dir = "$root\pyside" },
  @{ Name = 'CardioSys PySide Qt dialog'; Exe = $PythonW; Args = @("`"$root\pyside\cardiosys_qtwidgets.py`"", '--qt-dialog') + $common; Dir = "$root\pyside" },
  @{ Name = 'CardioSys PySide QML'; Exe = $PythonW; Args = @("`"$root\pyside\cardiosys_qml.py`"") + $common; Dir = "$root\pyside" },
  @{ Name = 'CardioSys PySide QML Window'; Exe = $PythonW; Args = @("`"$root\pyside\cardiosys_qml.py`"", '--window-root') + $common; Dir = "$root\pyside" },
  @{ Name = 'CardioSys PySide QML plain'; Exe = $PythonW; Args = @("`"$root\pyside\cardiosys_qml.py`"", '--no-a11y', '--no-names') + $common; Dir = "$root\pyside" },
  @{ Name = 'CardioSys PySide QML bare a11y'; Exe = $PythonW; Args = @("`"$root\pyside\cardiosys_qml.py`"", '--bare') + $common; Dir = "$root\pyside" },
  @{ Name = 'CardioSys PySide QML bare'; Exe = $PythonW; Args = @("`"$root\pyside\cardiosys_qml.py`"", '--bare', '--no-a11y', '--no-names') + $common; Dir = "$root\pyside" },
  @{ Name = 'CardioSys PySide Web'; Exe = $PythonW; Args = @("`"$root\pyside\cardiosys_qtweb.py`"", '--cdp-port', "$($Port + 2)") + $common; Dir = "$root\pyside" },
  @{ Name = 'CardioSys PySide Web no CDP'; Exe = $PythonW; Args = @("`"$root\pyside\cardiosys_qtweb.py`"") + $common; Dir = "$root\pyside" },
  @{ Name = 'CardioSys CefSharp WinForms CDP'; Exe = "$root\cefsharp\forms\bin\Release\net10.0-windows\CardioSysCefForms.exe"; Args = @('--cdp-port', "$($Port + 4)") + $common; Dir = "$root\cefsharp\forms" },
  @{ Name = 'CardioSys CefSharp WinForms CDP a11y'; Exe = "$root\cefsharp\forms\bin\Release\net10.0-windows\CardioSysCefForms.exe"; Args = @('--cdp-port', "$($Port + 4)") + @('--a11y') + $common; Dir = "$root\cefsharp\forms" },
  @{ Name = 'CardioSys CefSharp WinForms'; Exe = "$root\cefsharp\forms\bin\Release\net10.0-windows\CardioSysCefForms.exe"; Args = $common; Dir = "$root\cefsharp\forms" },
  @{ Name = 'CardioSys CefSharp WinForms a11y'; Exe = "$root\cefsharp\forms\bin\Release\net10.0-windows\CardioSysCefForms.exe"; Args = @('--a11y') + $common; Dir = "$root\cefsharp\forms" },
  @{ Name = 'CardioSys CefSharp WPF CDP'; Exe = "$root\cefsharp\wpf\bin\Release\net10.0-windows\CardioSysCefWpf.exe"; Args = @('--cdp-port', "$($Port + 5)") + $common; Dir = "$root\cefsharp\wpf" },
  @{ Name = 'CardioSys CefSharp WPF CDP a11y'; Exe = "$root\cefsharp\wpf\bin\Release\net10.0-windows\CardioSysCefWpf.exe"; Args = @('--cdp-port', "$($Port + 5)") + @('--a11y') + $common; Dir = "$root\cefsharp\wpf" },
  @{ Name = 'CardioSys CefSharp WPF'; Exe = "$root\cefsharp\wpf\bin\Release\net10.0-windows\CardioSysCefWpf.exe"; Args = $common; Dir = "$root\cefsharp\wpf" },
  @{ Name = 'CardioSys CefSharp WPF a11y'; Exe = "$root\cefsharp\wpf\bin\Release\net10.0-windows\CardioSysCefWpf.exe"; Args = @('--a11y') + $common; Dir = "$root\cefsharp\wpf" },
  @{ Name = 'CardioSys HTA'; Exe = "$env:SystemRoot\System32\mshta.exe"; Args = @("`"$root\mshtml\page\cardiosys.hta`"") + $common; Dir = "$root\mshtml\page" }
)

$shell = New-Object -ComObject WScript.Shell
foreach ($a in $apps) {
  $path = Join-Path $here ($a.Name + '.lnk')
  if (-not $a.Exe -or -not (Test-Path $a.Exe)) {
    if (Test-Path $path) { Remove-Item $path }
    Write-Output "skip  $($a.Name) (not built)"
    continue
  }
  $lnk = $shell.CreateShortcut($path)
  $lnk.TargetPath = $a.Exe
  $lnk.Arguments = ($a.Args -join ' ')
  $lnk.WorkingDirectory = $a.Dir
  $lnk.Save()
  Write-Output "wrote $($a.Name).lnk  $($lnk.Arguments)"
}
