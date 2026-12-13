@echo off
rem Builds the two mixed-hosting CardioSys apps, each for .NET Framework 4.8 and .NET 10:
rem   wpfhost\bin\Release\{net48,net10.0-windows}\CardioSysWpfHost.exe      WPF hosting WinForms
rem   formshost\bin\Release\{net48,net10.0-windows}\CardioSysFormsHost.exe  WinForms hosting WPF
setlocal
cd /d "%~dp0"
set DOTNET=dotnet
if exist "%ProgramFiles%\dotnet\dotnet.exe" set DOTNET="%ProgramFiles%\dotnet\dotnet.exe"
%DOTNET% build wpfhost\CardioSysWpfHost.csproj -c Release -nologo -v q || exit /b 1
%DOTNET% build formshost\CardioSysFormsHost.csproj -c Release -nologo -v q || exit /b 1
echo Built the mixed-hosting apps.
