@echo off
rem Builds the Qt C++ CardioSys into stress\qt\build\ and copies the Qt runtime next to the exe.
rem   stress\qt\build.cmd            (uses QT_DIR, default C:\Qt\6.12.1\msvc2022_64)
setlocal
if "%QT_DIR%"=="" set QT_DIR=C:\Qt\6.12.1\msvc2022_64
set VCVARS=C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat
if not exist "%VCVARS%" set VCVARS=C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat
set NINJA=C:\Qt\Tools\Ninja\ninja.exe
set CMAKE=C:\Qt\Tools\CMake_64\bin\cmake.exe
call "%VCVARS%" >nul || exit /b 1
cd /d "%~dp0"
"%CMAKE%" -S . -B build -G Ninja -DCMAKE_MAKE_PROGRAM="%NINJA%" -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH="%QT_DIR%" || exit /b 1
"%CMAKE%" --build build || exit /b 1
"%QT_DIR%\bin\windeployqt.exe" --release --no-translations --no-system-d3d-compiler --no-opengl-sw build\CardioSysQt.exe || exit /b 1
echo Built %~dp0build\CardioSysQt.exe
