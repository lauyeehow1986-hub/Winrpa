@echo off
rem Builds CardioSys JavaFX with JDK 25 against the OpenJFX SDK: build\classes\CardioSysFX*.class.
rem The SDK is the zip from gluonhq.com unpacked under %USERPROFILE%\winrpa-tools (javafx-sdk-NN);
rem set JAVAFX_SDK to use another. It has the javafx.* module jars (lib) and the native DLLs
rem (bin), which is all javac and the java launcher need; jpackage would also need the jmods.
setlocal
cd /d "%~dp0"
set JDK=C:\Program Files\Eclipse Adoptium\jdk-25.0.4.7-hotspot\bin
if not exist "%JDK%\javac.exe" (echo JDK 25 not found at %JDK% & exit /b 1)
if not defined JAVAFX_SDK for /d %%d in ("%USERPROFILE%\winrpa-tools\javafx-sdk-*") do set "JAVAFX_SDK=%%d"
if not exist "%JAVAFX_SDK%\lib\javafx.controls.jar" (echo OpenJFX SDK not found; set JAVAFX_SDK & exit /b 1)
if exist build rmdir /s /q build
mkdir build\classes
"%JDK%\javac.exe" --release 21 -encoding UTF-8 --module-path "%JAVAFX_SDK%\lib" --add-modules javafx.controls -d build\classes CardioSysFX.java || exit /b 1
echo built build\classes with %JAVAFX_SDK%
echo run: "%JDK%\javaw.exe" --module-path "%JAVAFX_SDK%\lib" --add-modules javafx.controls -cp build\classes CardioSysFX
