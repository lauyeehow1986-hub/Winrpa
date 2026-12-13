@echo off
rem Builds the three WinForms CardioSys variants into build\:
rem   build\net48\         .NET Framework 4.8
rem   build\net48-legacy\  the same exe with the legacy accessibility switches on
rem   build\net10\         .NET 10
setlocal
cd /d "%~dp0"
set DOTNET=dotnet
if exist "%ProgramFiles%\dotnet\dotnet.exe" set DOTNET="%ProgramFiles%\dotnet\dotnet.exe"
%DOTNET% build CardioSysWinForms.csproj -c Release -nologo -v q || exit /b 1
if exist build rmdir /s /q build
xcopy /e /i /q bin\Release\net48 build\net48 >nul || exit /b 1
xcopy /e /i /q bin\Release\net48 build\net48-legacy >nul || exit /b 1
copy /y app.legacy.config build\net48-legacy\CardioSysWinForms.exe.config >nul || exit /b 1
xcopy /e /i /q bin\Release\net10.0-windows build\net10 >nul || exit /b 1
echo Built build\net48, build\net48-legacy and build\net10.
