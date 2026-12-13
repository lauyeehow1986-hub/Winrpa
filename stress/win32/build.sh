#!/usr/bin/env bash
# Builds cardiosys-win32.exe with the Rtools MinGW toolchain (no Visual Studio needed).
set -euo pipefail
cd "$(dirname "$0")"
TC="${TC:-/c/rtools45/x86_64-w64-mingw32.static.posix/bin}"
export PATH="$TC:/c/rtools45/usr/bin:$PATH"
"$TC/windres.exe" app.rc -O coff -o app.res
"$TC/g++.exe" -std=c++17 -O2 -Wall -municode -mwindows -static -o cardiosys-win32.exe main.cpp app.res \
  -lcomctl32 -lcomdlg32 -lole32 -lshell32 -luuid -lgdi32
echo "built $(pwd)/cardiosys-win32.exe"
