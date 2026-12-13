@echo off
rem Wraps the Windows Media Player control with AxImp (Windows SDK), then builds
rem build\CardioSysAxHost.exe (.NET Framework 4.8, 32-bit).
setlocal
cd /d "%~dp0"
set AXIMP=%ProgramFiles(x86)%\Microsoft SDKs\Windows\v10.0A\bin\NETFX 4.8 Tools\AxImp.exe
if not exist "%AXIMP%" (echo AxImp not found at "%AXIMP%" & exit /b 1)
if not exist interop mkdir interop
pushd interop
"%AXIMP%" "%SystemRoot%\System32\wmp.dll" /nologo || (popd & exit /b 1)
popd
set DOTNET=dotnet
if exist "%ProgramFiles%\dotnet\dotnet.exe" set DOTNET="%ProgramFiles%\dotnet\dotnet.exe"
%DOTNET% build CardioSysAxHost.csproj -c Release -nologo -v q -o build || exit /b 1
echo Built build\CardioSysAxHost.exe.
