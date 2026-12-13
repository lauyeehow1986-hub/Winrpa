@echo off
rem Builds main.cpp with Visual C++ into build\:
rem   build\cardiosys-win32-x64.exe  64-bit, DPI-aware
rem   build\cardiosys-win32-x86.exe  32-bit, DPI-unaware (a 64-bit robot must use 32-bit LVITEMs on it)
setlocal
cd /d "%~dp0"
set VCV=%ProgramFiles%\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build
if not exist "%VCV%\vcvars64.bat" (echo Visual C++ not found at "%VCV%" & exit /b 1)
if not exist build mkdir build
call :one x64 vcvars64.bat app.manifest || exit /b 1
call :one x86 vcvars32.bat app.unaware.manifest || exit /b 1
exit /b 0

:one
setlocal
call "%VCV%\%2" >nul || exit /b 1
cl /nologo /utf-8 /std:c++17 /EHsc /O2 /W3 /MT /D_CRT_SECURE_NO_WARNINGS /Fobuild\main-%1.obj /Febuild\cardiosys-win32-%1.exe main.cpp ^
  /link /SUBSYSTEM:WINDOWS /MANIFEST:EMBED /MANIFESTUAC:NO /MANIFESTINPUT:%3 ^
  user32.lib gdi32.lib comctl32.lib comdlg32.lib ole32.lib shell32.lib uuid.lib advapi32.lib || exit /b 1
echo built build\cardiosys-win32-%1.exe
exit /b 0
