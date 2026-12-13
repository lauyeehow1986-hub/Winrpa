@echo off
rem Builds main.cpp with Visual C++ and ATL into build\cardiosys-atl.exe (64-bit).
setlocal
cd /d "%~dp0"
set VCV=%ProgramFiles%\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build
if not exist "%VCV%\vcvars64.bat" (echo Visual C++ not found at "%VCV%" & exit /b 1)
if not exist build mkdir build
call "%VCV%\vcvars64.bat" >nul || exit /b 1
cl /nologo /utf-8 /std:c++17 /EHsc /O2 /W3 /MT /DUNICODE /D_UNICODE /D_CRT_SECURE_NO_WARNINGS ^
  /Fobuild\main.obj /Febuild\cardiosys-atl.exe main.cpp ^
  /link /SUBSYSTEM:WINDOWS /MANIFEST:EMBED /MANIFESTUAC:NO /MANIFESTINPUT:app.manifest ^
  user32.lib gdi32.lib comctl32.lib ole32.lib oleaut32.lib shell32.lib uuid.lib advapi32.lib || exit /b 1
echo built build\cardiosys-atl.exe
