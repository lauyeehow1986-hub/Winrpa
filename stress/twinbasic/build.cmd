@echo off
rem Builds CardioSys twinBASIC: build\Build\CardioSysTB_win32.exe (32-bit, like a VB6 exe).
rem make_project.py writes build\CardioSysTB.twinproj from src\*.twin and the form layouts in it;
rem the twinBASIC IDE then compiles that headlessly (--buildAndExit32) and exits.
rem twinBASIC is the BETA zip from twinbasic.com unpacked under %USERPROFILE%\winrpa-tools
rem (twinBASIC-NNNN); set TWINBASIC to use another folder. The first run of a new install shows
rem its licence and first-run pages once; accept those in the IDE, then build again.
setlocal
cd /d "%~dp0"
if not defined TWINBASIC for /d %%d in ("%USERPROFILE%\winrpa-tools\twinBASIC-*") do set "TWINBASIC=%%d"
if not exist "%TWINBASIC%\twinBASIC.exe" (echo twinBASIC not found; set TWINBASIC & exit /b 1)
if exist build rmdir /s /q build
python make_project.py || exit /b 1
"%TWINBASIC%\twinBASIC.exe" "%CD%\build\CardioSysTB.twinproj" --buildAndExit32
if not exist build\Build\CardioSysTB_win32.exe (echo build failed; open build\CardioSysTB.twinproj in the IDE to see why & exit /b 1)
echo built build\Build\CardioSysTB_win32.exe
