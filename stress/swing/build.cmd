@echo off
rem Builds CardioSys Swing with JDK 25: classes -> jar -> jpackage app-image (build\CardioSysSwing\CardioSysSwing.exe).
rem jpackage --type app-image needs no installer toolset (no WiX).
setlocal
cd /d "%~dp0"
set JDK=C:\Program Files\Eclipse Adoptium\jdk-25.0.4.7-hotspot\bin
if not exist "%JDK%\javac.exe" (echo JDK 25 not found at %JDK% & exit /b 1)
if exist build rmdir /s /q build
mkdir build\classes build\jar
"%JDK%\javac.exe" --release 21 -encoding UTF-8 -d build\classes CardioSysSwing.java || exit /b 1
"%JDK%\jar.exe" --create --file build\jar\CardioSysSwing.jar --main-class CardioSysSwing -C build\classes . || exit /b 1
"%JDK%\jpackage.exe" --type app-image --name CardioSysSwing --input build\jar --main-jar CardioSysSwing.jar --dest build --java-options "-Dfile.encoding=UTF-8" || exit /b 1
echo built build\CardioSysSwing\CardioSysSwing.exe
