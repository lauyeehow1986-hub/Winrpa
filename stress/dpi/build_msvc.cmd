@echo off
rem Builds the E1 DPI tools with Visual C++ into build\:
rem   dpiscale.exe                         read or set the display scale
rem   dpiof.exe                            print running processes' DPI awareness
rem   dpi-probe-unaware.exe / -system.exe / -pmv2.exe   one click probe, three DPI manifests
setlocal
cd /d "%~dp0"
set VCV=%ProgramFiles%\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build
if not exist "%VCV%\vcvars64.bat" (echo Visual C++ not found at "%VCV%" & exit /b 1)
call "%VCV%\vcvars64.bat" >nul || exit /b 1
if not exist build mkdir build
set CL_OPTS=/nologo /utf-8 /std:c++17 /EHsc /O2 /W3 /MT /D_CRT_SECURE_NO_WARNINGS
cl %CL_OPTS% /Fobuild\dpiscale.obj /Febuild\dpiscale.exe dpiscale.cpp /link user32.lib || exit /b 1
cl %CL_OPTS% /Fobuild\dpiof.obj /Febuild\dpiof.exe dpiof.cpp /link user32.lib || exit /b 1
for %%m in (unaware system pmv2) do (
  cl %CL_OPTS% /Fobuild\probe-%%m.obj /Febuild\dpi-probe-%%m.exe probe.cpp ^
    /link /SUBSYSTEM:WINDOWS /MANIFEST:EMBED /MANIFESTUAC:NO /MANIFESTINPUT:probe.%%m.manifest ^
    user32.lib gdi32.lib comctl32.lib shcore.lib shell32.lib || exit /b 1
)
exit /b 0
