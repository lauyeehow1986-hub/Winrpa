@echo off
rem Builds main.cpp with Visual C++ and MFC (in a DLL: /MD /D_AFXDLL) into build\cardiosys-mfc.exe (64-bit).
rem Needs the Visual Studio component Microsoft.VisualStudio.Component.VC.ATLMFC.
setlocal
cd /d "%~dp0"
set VCV=%ProgramFiles%\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build
if not exist "%VCV%\vcvars64.bat" (echo Visual C++ not found at "%VCV%" & exit /b 1)
if not exist build mkdir build
call "%VCV%\vcvars64.bat" >nul || exit /b 1
cl /nologo /utf-8 /std:c++17 /EHsc /O2 /W3 /MD /D_AFXDLL /DUNICODE /D_UNICODE /D_CRT_SECURE_NO_WARNINGS ^
  /Fobuild\main.obj /Febuild\cardiosys-mfc.exe main.cpp ^
  /link /SUBSYSTEM:WINDOWS /ENTRY:wWinMainCRTStartup /MANIFEST:EMBED /MANIFESTUAC:NO /MANIFESTINPUT:app.manifest || exit /b 1
echo built build\cardiosys-mfc.exe
